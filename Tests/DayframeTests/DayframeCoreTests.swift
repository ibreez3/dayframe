import Foundation
import XCTest
@testable import DayframeCore

final class DayframeCoreTests: XCTestCase {
    func testDecodeBingResponseAndDerivedProperties() throws {
        let json = """
        {
          "images": [
            {
              "startdate": "20261220",
              "fullstartdate": "202612201600",
              "enddate": "20261221",
              "url": "/th?id=OHR.BNPsunrise_ZH-CN2905271043_1920x1080.jpg&rf=LaDigue_1920x1080.jpg&pid=hp",
              "urlbase": "/th?id=OHR.BNPsunrise_ZH-CN2905271043",
              "copyright": "梦莲湖，班夫国家公园，加拿大 (© sara_winter/Getty Images)",
              "copyrightlink": "https://www.bing.com/search?q=banff",
              "title": "班夫的美景"
            }
          ]
        }
        """

        let response = try JSONDecoder().decode(BingResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.images.count, 1)

        let image = response.images[0]
        XCTAssertEqual(image.id, "20261221")
        XCTAssertEqual(image.displayTitle, "班夫的美景")
        XCTAssertEqual(image.displayDate, "12-21")
        XCTAssertEqual(
            image.uhdURL?.absoluteString,
            "https://www.bing.com/th?id=OHR.BNPsunrise_ZH-CN2905271043_UHD.jpg"
        )
        XCTAssertEqual(
            image.fallbackURL?.absoluteString,
            "https://www.bing.com/th?id=OHR.BNPsunrise_ZH-CN2905271043_1920x1080.jpg&rf=LaDigue_1920x1080.jpg&pid=hp"
        )
        XCTAssertEqual(image.infoURL?.absoluteString, "https://www.bing.com/search?q=banff")
    }

    func testDisplayTitleFallsBackToCopyrightAndRejectsNonHTTPInfoURL() {
        let image = BingImage(
            startdate: "20261220",
            enddate: "20261221",
            url: "/fallback.jpg",
            urlbase: "/base",
            copyright: "梦莲湖，班夫国家公园 (© Author)",
            copyrightlink: "javascript:alert(1)",
            title: "   "
        )
        XCTAssertEqual(image.displayTitle, "梦莲湖，班夫国家公园")
        XCTAssertNil(image.infoURL)
    }

    func testIsValidImageData() {
        var jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        jpeg.append(Data(repeating: 0x00, count: 2048))
        XCTAssertTrue(BingClient.isValidImageData(jpeg))

        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(Data(repeating: 0x00, count: 2048))
        XCTAssertTrue(BingClient.isValidImageData(png))

        let tinyJpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        XCTAssertFalse(BingClient.isValidImageData(tinyJpeg))

        let html = Data(repeating: 0x3C, count: 2048)
        XCTAssertFalse(BingClient.isValidImageData(html))
    }

    func testPruneOldWallpapersKeepsExactlySevenDays() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("dayframe-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

        let store = WallpaperStore(directoryURL: tempDir, retentionDays: 7)
        let payload = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x11, count: 2048)

        let keys = [
            "20261212", "20261213", "20261214",
            "20261215", "20261216", "20261217", "20261218", "20261219", "20261220", "20261221",
        ]
        for key in keys {
            _ = try store.saveImageData(payload, dateKey: key)
        }

        let tmpFile = tempDir.appendingPathComponent("download.tmp")
        try payload.write(to: tmpFile)

        let undatedOld = tempDir.appendingPathComponent("orphan.jpg")
        try payload.write(to: undatedOld)
        let oldDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12))!
        try fm.setAttributes([.modificationDate: oldDate], ofItemAtPath: undatedOld.path)

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 18))!
        let removed = try store.pruneOldWallpapers(now: now, calendar: calendar)
        let removedNames = Set(removed.map(\.lastPathComponent))

        XCTAssertEqual(
            removedNames,
            Set(["bing-20261212.jpg", "bing-20261213.jpg", "bing-20261214.jpg", "download.tmp", "orphan.jpg"])
        )

        let remaining = try fm.contentsOfDirectory(atPath: tempDir.path).sorted()
        XCTAssertEqual(
            remaining,
            [
                "bing-20261215.jpg",
                "bing-20261216.jpg",
                "bing-20261217.jpg",
                "bing-20261218.jpg",
                "bing-20261219.jpg",
                "bing-20261220.jpg",
                "bing-20261221.jpg",
            ]
        )

        XCTAssertFalse(store.isWithinRetention(dateKey: "20261214", now: now, calendar: calendar))
        XCTAssertTrue(store.isWithinRetention(dateKey: "20261215", now: now, calendar: calendar))
        XCTAssertNil(WallpaperStore.parseDateKey("20260230", calendar: calendar))
    }

    func testSaveExistingFileAndCacheStats() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("dayframe-stats-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let store = WallpaperStore(directoryURL: tempDir, retentionDays: 7)
        XCTAssertEqual(store.cacheStats(), CacheStats(fileCount: 0, totalBytes: 0))
        XCTAssertNil(store.existingFileURL(forDateKey: "20261221"))

        let payload = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x22, count: 2048)
        let saved = try store.saveImageData(payload, dateKey: "20261221")
        XCTAssertEqual(store.existingFileURL(forDateKey: "20261221")?.standardizedFileURL, saved.standardizedFileURL)
        XCTAssertEqual(store.cacheStats(), CacheStats(fileCount: 1, totalBytes: Int64(payload.count)))
    }
}
