import Foundation

public struct CacheStats: Equatable, Sendable {
    public let fileCount: Int
    public let totalBytes: Int64

    public init(fileCount: Int, totalBytes: Int64) {
        self.fileCount = fileCount
        self.totalBytes = totalBytes
    }
}

public struct WallpaperStore: Sendable {
    private static let allowedExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    private static let managedPrefixes: [String] = ["bing-", "wh-"]

    public let directoryURL: URL
    public let retentionDays: Int

    public init(
        directoryURL: URL = WallpaperStore.defaultDirectoryURL(),
        retentionDays: Int = 7
    ) {
        self.directoryURL = directoryURL
        self.retentionDays = max(1, retentionDays)
    }

    public static func defaultDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Dayframe", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
    }

    public func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    public func fileURL(forDateKey dateKey: String) -> URL {
        fileURL(prefix: "bing", dateKey: dateKey, suffix: nil, fileExtension: "jpg")
    }

    public func fileURL(
        prefix: String,
        dateKey: String,
        suffix: String? = nil,
        fileExtension: String = "jpg"
    ) -> URL {
        let safePrefix = Self.sanitizeSegment(prefix)
        let safeDate = dateKey.filter { $0.isASCII && $0.isNumber }
        let safeExtRaw = fileExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let safeExt = Self.allowedExtensions.contains(safeExtRaw) ? safeExtRaw : "jpg"

        var name = "\(safePrefix)-\(safeDate)"
        if let suffix {
            let safeSuffix = Self.sanitizeSegment(suffix)
            if !safeSuffix.isEmpty {
                name += "-\(safeSuffix)"
            }
        }
        return directoryURL.appendingPathComponent("\(name).\(safeExt)", isDirectory: false)
    }

    public func existingFileURL(forDateKey dateKey: String) -> URL? {
        existingFileURL(prefix: "bing", dateKey: dateKey, suffix: nil, fileExtension: "jpg")
    }

    public func existingFileURL(
        prefix: String,
        dateKey: String,
        suffix: String? = nil,
        fileExtension: String = "jpg"
    ) -> URL? {
        let url = fileURL(prefix: prefix, dateKey: dateKey, suffix: suffix, fileExtension: fileExtension)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let size = values.fileSize,
              size >= 1024
        else {
            return nil
        }
        return url
    }

    public func existingWallhavenFileURL(
        wallhavenID: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> URL? {
        let fm = FileManager.default
        let safeID = Self.sanitizeSegment(wallhavenID)
        guard !safeID.isEmpty,
              fm.fileExists(atPath: directoryURL.path),
              let items = try? fm.contentsOfDirectory(
                  at: directoryURL,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles]
              )
        else {
            return nil
        }

        let targetSuffix = "-\(safeID)"
        var newestMatch: (dateKey: String, url: URL)?
        for item in items {
            let ext = item.pathExtension.lowercased()
            guard Self.allowedExtensions.contains(ext) else { continue }
            let stem = item.deletingPathExtension().lastPathComponent
            guard stem.hasPrefix("wh-"), stem.hasSuffix(targetSuffix) else { continue }
            guard let dateKey = Self.extractDateKey(fromFilename: item.lastPathComponent),
                  isWithinRetention(dateKey: dateKey, now: now, calendar: calendar)
            else {
                continue
            }
            guard let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize,
                  size >= 1024
            else {
                continue
            }
            if newestMatch == nil || dateKey > newestMatch!.dateKey {
                newestMatch = (dateKey, item)
            }
        }
        return newestMatch?.url
    }

    public func saveImageData(_ data: Data, dateKey: String) throws -> URL {
        try saveImageData(data, prefix: "bing", dateKey: dateKey, suffix: nil, fileExtension: "jpg")
    }

    public func saveImageData(
        _ data: Data,
        prefix: String,
        dateKey: String,
        suffix: String? = nil,
        fileExtension: String = "jpg"
    ) throws -> URL {
        try ensureDirectory()
        let destination = fileURL(prefix: prefix, dateKey: dateKey, suffix: suffix, fileExtension: fileExtension)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    public func prunePoetryVariants(forDateKey dateKey: String, keepingURL: URL? = nil) {
        prunePoetryVariants(forDateKey: dateKey, keepingURLs: keepingURL.map { [$0] } ?? [])
    }

    public func prunePoetryVariants(forDateKey dateKey: String, keepingURLs: Set<URL>) {
        let fm = FileManager.default
        let safeDate = dateKey.filter { $0.isASCII && $0.isNumber }
        guard safeDate.count == 8,
              fm.fileExists(atPath: directoryURL.path),
              let items = try? fm.contentsOfDirectory(
                  at: directoryURL,
                  includingPropertiesForKeys: [.isRegularFileKey],
                  options: [.skipsHiddenFiles]
              )
        else {
            return
        }

        let targetPrefix = "bing-\(safeDate)-poem-"
        let keepPaths = Set(keepingURLs.map { $0.standardizedFileURL.path })
        for item in items {
            let name = item.lastPathComponent
            guard name.hasPrefix(targetPrefix),
                  Self.allowedExtensions.contains(item.pathExtension.lowercased())
            else {
                continue
            }
            if keepPaths.contains(item.standardizedFileURL.path) {
                continue
            }
            try? fm.removeItem(at: item)
        }
    }

    public static func dateKey(from date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "%04d%02d%02d", year, month, day)
    }

    public static func parseDateKey(_ key: String, calendar: Calendar = .current) -> Date? {
        guard key.count == 8, key.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        let yearStr = key.prefix(4)
        let monthStart = key.index(key.startIndex, offsetBy: 4)
        let dayStart = key.index(key.startIndex, offsetBy: 6)
        guard let year = Int(yearStr),
              let month = Int(key[monthStart..<dayStart]),
              let day = Int(key[dayStart...])
        else {
            return nil
        }
        var components = DateComponents()
        components.calendar = calendar
        components.year = year
        components.month = month
        components.day = day
        guard let date = calendar.date(from: components),
              dateKey(from: date, calendar: calendar) == key
        else {
            return nil
        }
        return date
    }

    public static func extractDateKey(fromFilename filename: String) -> String? {
        let nsURL = URL(fileURLWithPath: filename)
        let ext = nsURL.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            return nil
        }
        let stem = nsURL.deletingPathExtension().lastPathComponent
        guard let matchedPrefix = managedPrefixes.first(where: { stem.hasPrefix($0) }) else {
            return nil
        }
        let remainder = stem.dropFirst(matchedPrefix.count)
        guard remainder.count >= 8 else {
            return nil
        }
        let keySub = remainder.prefix(8)
        guard keySub.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        if remainder.count > 8 {
            let nextIndex = remainder.index(remainder.startIndex, offsetBy: 8)
            guard remainder[nextIndex] == "-", remainder.count > 9 else {
                return nil
            }
        }
        return String(keySub)
    }

    public func cutoffDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let startOfToday = calendar.startOfDay(for: now)
        // retentionDays = 7 keeps today plus the previous 6 calendar days.
        return calendar.date(byAdding: .day, value: -(retentionDays - 1), to: startOfToday) ?? startOfToday
    }

    public func isWithinRetention(dateKey: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let date = Self.parseDateKey(dateKey, calendar: calendar) else {
            return false
        }
        return date >= cutoffDate(now: now, calendar: calendar)
    }

    @discardableResult
    public func pruneOldWallpapers(now: Date = Date(), calendar: Calendar = .current) throws -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directoryURL.path) else {
            return []
        }

        let cutoff = cutoffDate(now: now, calendar: calendar)
        let items = try fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        var removed: [URL] = []
        for item in items {
            let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }

            let ext = item.pathExtension.lowercased()
            if ext == "tmp" || ext == "part" {
                try fm.removeItem(at: item)
                removed.append(item)
                continue
            }

            if let key = Self.extractDateKey(fromFilename: item.lastPathComponent),
               let fileDate = Self.parseDateKey(key, calendar: calendar)
            {
                if fileDate < cutoff {
                    try fm.removeItem(at: item)
                    removed.append(item)
                }
                continue
            }

            if let mtime = values?.contentModificationDate, mtime < cutoff {
                try fm.removeItem(at: item)
                removed.append(item)
            }
        }
        return removed
    }

    public func cacheStats() -> CacheStats {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directoryURL.path),
              let items = try? fm.contentsOfDirectory(
                  at: directoryURL,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles]
              )
        else {
            return CacheStats(fileCount: 0, totalBytes: 0)
        }

        var count = 0
        var totalBytes: Int64 = 0
        for item in items {
            guard let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else {
                continue
            }
            count += 1
            totalBytes += Int64(values.fileSize ?? 0)
        }
        return CacheStats(fileCount: count, totalBytes: totalBytes)
    }

    private static func sanitizeSegment(_ value: String) -> String {
        value.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
}
