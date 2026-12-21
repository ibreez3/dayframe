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
        let sanitized = dateKey.filter { $0.isASCII && $0.isNumber }
        return directoryURL.appendingPathComponent("bing-\(sanitized).jpg", isDirectory: false)
    }

    public func existingFileURL(forDateKey dateKey: String) -> URL? {
        let url = fileURL(forDateKey: dateKey)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let size = values.fileSize,
              size >= 1024
        else {
            return nil
        }
        return url
    }

    public func saveImageData(_ data: Data, dateKey: String) throws -> URL {
        try ensureDirectory()
        let destination = fileURL(forDateKey: dateKey)
        try data.write(to: destination, options: .atomic)
        return destination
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
        guard filename.hasPrefix("bing-"), filename.hasSuffix(".jpg") else {
            return nil
        }
        let start = filename.index(filename.startIndex, offsetBy: 5)
        let end = filename.index(filename.endIndex, offsetBy: -4)
        guard start < end else { return nil }
        let key = String(filename[start..<end])
        guard key.count == 8, key.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return key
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
}
