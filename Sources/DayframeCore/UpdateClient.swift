import CryptoKit
import Foundation

public struct SemanticVersion: Comparable, Equatable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        if let suffixStart = text.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            text = String(text[..<suffixStart])
        }
        guard !text.isEmpty else { return nil }

        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }

        var values: [Int] = []
        values.reserveCapacity(3)
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let number = Int(part),
                  number >= 0
            else {
                return nil
            }
            values.append(number)
        }
        self.major = values[0]
        self.minor = values[1]
        self.patch = values.count == 3 ? values[2] : 0
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubRelease: Decodable, Sendable {
    public let tag_name: String
    public let html_url: String?
    public let draft: Bool?
    public let prerelease: Bool?
    public let assets: [GitHubReleaseAsset]

    public init(
        tag_name: String,
        html_url: String? = nil,
        draft: Bool? = nil,
        prerelease: Bool? = nil,
        assets: [GitHubReleaseAsset]
    ) {
        self.tag_name = tag_name
        self.html_url = html_url
        self.draft = draft
        self.prerelease = prerelease
        self.assets = assets
    }
}

public struct GitHubReleaseAsset: Decodable, Sendable {
    public let name: String
    public let browser_download_url: String
    public let size: Int64?
    public let digest: String?

    public init(
        name: String,
        browser_download_url: String,
        size: Int64? = nil,
        digest: String? = nil
    ) {
        self.name = name
        self.browser_download_url = browser_download_url
        self.size = size
        self.digest = digest
    }
}

public struct ReleaseUpdate: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let dmgName: String
    public let dmgURL: URL
    public let checksumURL: URL?
    public let expectedSHA256: String?
    public let releasePageURL: URL?

    public init(
        version: String,
        tagName: String,
        dmgName: String,
        dmgURL: URL,
        checksumURL: URL? = nil,
        expectedSHA256: String? = nil,
        releasePageURL: URL? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.dmgName = dmgName
        self.dmgURL = dmgURL
        self.checksumURL = checksumURL
        self.expectedSHA256 = expectedSHA256
        self.releasePageURL = releasePageURL
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(currentVersion: String, latestVersion: String)
    case updateAvailable(ReleaseUpdate)
}

public enum UpdateClientError: LocalizedError, Sendable {
    case invalidURL
    case rateLimited
    case httpError(Int)
    case invalidVersion(String)
    case noInstallerAsset

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "更新地址无效。"
        case .rateLimited:
            return "GitHub API 请求频率受限，请稍后再试。"
        case let .httpError(code):
            return "检查更新失败（HTTP \(code)）。"
        case let .invalidVersion(raw):
            return "无法解析版本号：\(raw)"
        case .noInstallerAsset:
            return "最新版本未包含可用的 macOS 安装包（.dmg）。"
        }
    }
}

public struct UpdateClient: Sendable {
    public static let defaultRepo = "ibreez3/dayframe"
    public static let releasesPageURL = URL(string: "https://github.com/ibreez3/dayframe/releases")!

    private let repo: String
    private let session: URLSession

    public init(repo: String = UpdateClient.defaultRepo, session: URLSession = .shared) {
        self.repo = repo
        self.session = session
    }

    public func checkForUpdate(currentVersion: String) async throws -> UpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw UpdateClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Dayframe/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateClientError.httpError(-1)
        }
        if http.statusCode == 403 || http.statusCode == 429 {
            throw UpdateClientError.rateLimited
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdateClientError.httpError(http.statusCode)
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        return try Self.evaluate(release: release, currentVersion: currentVersion)
    }

    public static func evaluate(release: GitHubRelease, currentVersion: String) throws -> UpdateCheckResult {
        guard let current = SemanticVersion(currentVersion) else {
            throw UpdateClientError.invalidVersion(currentVersion)
        }
        guard let latest = SemanticVersion(release.tag_name) else {
            throw UpdateClientError.invalidVersion(release.tag_name)
        }
        if latest <= current {
            return .upToDate(currentVersion: current.description, latestVersion: latest.description)
        }

        let dmgAsset = release.assets.first(where: {
            $0.name.lowercased().hasSuffix("-macos-universal.dmg")
        }) ?? release.assets.first(where: {
            $0.name.lowercased().hasSuffix(".dmg")
        })

        guard let dmgAsset,
              let dmgURL = URL(string: dmgAsset.browser_download_url),
              dmgURL.scheme?.lowercased() == "https"
        else {
            throw UpdateClientError.noInstallerAsset
        }

        let checksumAsset = release.assets.first(where: {
            $0.name == "SHA256SUMS.txt" || $0.name == "\(dmgAsset.name).sha256"
        })
        let checksumURL: URL? = checksumAsset.flatMap { asset in
            guard let parsed = URL(string: asset.browser_download_url),
                  parsed.scheme?.lowercased() == "https"
            else {
                return nil
            }
            return parsed
        }

        let digestSHA = Self.extractDigestSHA256(from: dmgAsset.digest)
        let releasePageURL: URL? = release.html_url.flatMap { raw in
            guard let parsed = URL(string: raw),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || scheme == "http"
            else {
                return nil
            }
            return parsed
        }

        return .updateAvailable(
            ReleaseUpdate(
                version: latest.description,
                tagName: release.tag_name,
                dmgName: dmgAsset.name,
                dmgURL: dmgURL,
                checksumURL: checksumURL,
                expectedSHA256: digestSHA,
                releasePageURL: releasePageURL
            )
        )
    }

    public func resolveExpectedSHA256(for update: ReleaseUpdate) async throws -> String? {
        if let existing = update.expectedSHA256, Self.isValidSHA256Hex(existing) {
            return existing.lowercased()
        }
        guard let checksumURL = update.checksumURL else {
            return nil
        }

        var request = URLRequest(url: checksumURL)
        request.setValue("Dayframe/Updater", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return Self.parseSHA256(from: text, matchingFilename: update.dmgName)
    }

    public static func parseSHA256(from text: String, matchingFilename filename: String) -> String? {
        let targetBase = URL(fileURLWithPath: filename).lastPathComponent.lowercased()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            guard isValidSHA256Hex(hash) else { continue }
            var namePart = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            if namePart.hasPrefix("*") {
                namePart.removeFirst()
            }
            let base = URL(fileURLWithPath: namePart).lastPathComponent.lowercased()
            if base == targetBase {
                return hash
            }
        }
        return nil
    }

    public static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func extractDigestSHA256(from digest: String?) -> String? {
        guard let digest = digest?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              digest.hasPrefix("sha256:")
        else {
            return nil
        }
        let hex = String(digest.dropFirst("sha256:".count))
        return isValidSHA256Hex(hex) ? hex : nil
    }

    private static func isValidSHA256Hex(_ value: String) -> Bool {
        guard value.count == 64 else { return false }
        return value.allSatisfy { ch in
            ch.isASCII && (ch.isNumber || ("a"..."f").contains(ch) || ("A"..."F").contains(ch))
        }
    }
}
