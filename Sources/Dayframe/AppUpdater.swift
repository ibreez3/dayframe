import DayframeCore
import Foundation

enum AppUpdateError: LocalizedError, Sendable {
    case notRunningFromAppBundle
    case targetNotWritable(String)
    case missingChecksum
    case checksumMismatch
    case dmgMountFailed(String)
    case appNotFoundInDMG
    case invalidDownloadedApp(String)
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .notRunningFromAppBundle:
            return "当前不是从 .app 应用包启动，无法原地更新。"
        case let .targetNotWritable(path):
            return "没有权限写入安装目录：\(path)"
        case .missingChecksum:
            return "未获取到有效的 SHA-256 校验值，已取消更新。"
        case .checksumMismatch:
            return "安装包 SHA-256 校验失败，已取消更新。"
        case let .dmgMountFailed(detail):
            return "挂载安装包失败：\(detail)"
        case .appNotFoundInDMG:
            return "安装包内未找到 Dayframe.app。"
        case let .invalidDownloadedApp(detail):
            return "新版本应用校验失败：\(detail)"
        case let .processFailed(detail):
            return "更新过程出错：\(detail)"
        }
    }
}

struct AppUpdater: Sendable {
    static let expectedBundleID = "io.github.ibreez3.dayframe"

    static func validateInstallTarget(_ targetAppURL: URL) throws {
        guard targetAppURL.pathExtension == "app" else {
            throw AppUpdateError.notRunningFromAppBundle
        }
        let parentDir = targetAppURL.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parentDir) else {
            throw AppUpdateError.targetNotWritable(parentDir)
        }
    }

    static func downloadAndStage(
        update: ReleaseUpdate,
        client: UpdateClient,
        onProgress: @MainActor @Sendable (String) -> Void
    ) async throws -> (stagedAppURL: URL, tempRootURL: URL) {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("dayframe-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        var keepTempRoot = false
        defer {
            if !keepTempRoot {
                try? fm.removeItem(at: tempRoot)
            }
        }

        await onProgress("正在下载 v\(update.version)...")
        var request = URLRequest(url: update.dmgURL)
        request.setValue("Dayframe/Updater", forHTTPHeaderField: "User-Agent")
        let (downloadedURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw UpdateClientError.httpError(code)
        }

        let dmgURL = tempRoot.appendingPathComponent("update.dmg", isDirectory: false)
        if fm.fileExists(atPath: dmgURL.path) {
            try fm.removeItem(at: dmgURL)
        }
        try fm.moveItem(at: downloadedURL, to: dmgURL)

        await onProgress("正在校验安装包...")
        guard let expectedSHA = try await client.resolveExpectedSHA256(for: update) else {
            throw AppUpdateError.missingChecksum
        }
        let actualSHA = try UpdateClient.sha256Hex(of: dmgURL)
        guard actualSHA == expectedSHA.lowercased() else {
            throw AppUpdateError.checksumMismatch
        }

        await onProgress("正在验证新版本应用...")
        let stagedAppURL = tempRoot.appendingPathComponent("Dayframe.app", isDirectory: true)
        let mountDir = tempRoot.appendingPathComponent("mount", isDirectory: true)
        try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

        try await Task.detached(priority: .userInitiated) {
            let attach = try runProcess(
                executable: "/usr/bin/hdiutil",
                arguments: ["attach", dmgURL.path, "-nobrowse", "-readonly", "-mountpoint", mountDir.path]
            )
            guard attach.exitCode == 0 else {
                throw AppUpdateError.dmgMountFailed(attach.output)
            }
            defer {
                _ = try? runProcess(
                    executable: "/usr/bin/hdiutil",
                    arguments: ["detach", mountDir.path, "-force"]
                )
            }

            let mountedAppURL = mountDir.appendingPathComponent("Dayframe.app", isDirectory: true)
            guard FileManager.default.fileExists(atPath: mountedAppURL.path) else {
                throw AppUpdateError.appNotFoundInDMG
            }

            let infoPlistURL = mountedAppURL.appendingPathComponent("Contents/Info.plist")
            guard let plistData = try? Data(contentsOf: infoPlistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
                  let bundleID = plist["CFBundleIdentifier"] as? String,
                  bundleID == expectedBundleID
            else {
                throw AppUpdateError.invalidDownloadedApp("Bundle ID 不匹配")
            }

            let verify = try runProcess(
                executable: "/usr/bin/codesign",
                arguments: ["--verify", "--deep", "--strict", mountedAppURL.path]
            )
            guard verify.exitCode == 0 else {
                throw AppUpdateError.invalidDownloadedApp("签名校验未通过：\(verify.output)")
            }

            let ditto = try runProcess(
                executable: "/usr/bin/ditto",
                arguments: [mountedAppURL.path, stagedAppURL.path]
            )
            guard ditto.exitCode == 0 else {
                throw AppUpdateError.processFailed("复制新版本失败：\(ditto.output)")
            }

            _ = try? runProcess(
                executable: "/usr/bin/xattr",
                arguments: ["-cr", stagedAppURL.path]
            )
        }.value

        keepTempRoot = true
        return (stagedAppURL, tempRoot)
    }

    static func launchReplaceAndRestart(
        stagedAppURL: URL,
        targetAppURL: URL,
        tempRootURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        try validateInstallTarget(targetAppURL)

        let script = #"""
        OLD_PID="$1"
        STAGED="$2"
        TARGET="$3"
        TEMP_ROOT="$4"
        BACKUP="${TARGET}.backup.${OLD_PID}"

        i=0
        while kill -0 "$OLD_PID" 2>/dev/null && [ "$i" -lt 100 ]; do
          sleep 0.1
          i=$((i + 1))
        done

        rm -rf "$BACKUP"
        if [ -e "$TARGET" ]; then
          mv "$TARGET" "$BACKUP" || exit 1
        fi
        if ! mv "$STAGED" "$TARGET"; then
          if [ -e "$BACKUP" ]; then
            mv "$BACKUP" "$TARGET"
          fi
          rm -rf "$TEMP_ROOT"
          exit 1
        fi

        /usr/bin/xattr -cr "$TARGET" 2>/dev/null || true
        rm -rf "$BACKUP" "$TEMP_ROOT"
        /usr/bin/open "$TARGET"
        """#

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            script,
            "dayframe-updater",
            String(currentPID),
            stagedAppURL.path,
            targetAppURL.path,
            tempRootURL.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private static func runProcess(executable: String, arguments: [String]) throws -> (exitCode: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (process.terminationStatus, text)
    }
}
