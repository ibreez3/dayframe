import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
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

        let item = image.toWallpaperItem()
        XCTAssertEqual(item.channel, .bing)
        XCTAssertEqual(item.badge, "12-21")
        XCTAssertEqual(item.cacheToken, "20261221")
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
        XCTAssertEqual(BingClient.imageExtension(for: jpeg), "jpg")

        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png.append(Data(repeating: 0x00, count: 2048))
        XCTAssertTrue(BingClient.isValidImageData(png))
        XCTAssertEqual(BingClient.imageExtension(for: png), "png")

        let tinyJpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        XCTAssertFalse(BingClient.isValidImageData(tinyJpeg))

        let html = Data(repeating: 0x3C, count: 2048)
        XCTAssertFalse(BingClient.isValidImageData(html))
    }

    func testWallhavenSearchURLAndDecoding() throws {
        XCTAssertNil(WallhavenClient.searchURL(for: .bing))

        let expectedQueries: [(WallpaperChannel, String?)] = [
            (.anime, nil),
            (.gaming, "gaming"),
            (.minimal, "minimalism"),
            (.scifi, "sci-fi"),
        ]
        for (channel, expectedQ) in expectedQueries {
            let url = try XCTUnwrap(WallhavenClient.searchURL(for: channel))
            let comps = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let dict = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(dict["purity"], "100")
            XCTAssertEqual(dict["ratios"], "16x9,16x10")
            XCTAssertEqual(dict["atleast"], "2560x1440")
            XCTAssertEqual(dict["sorting"], "toplist")
            if let expectedQ {
                XCTAssertEqual(dict["q"], expectedQ)
            } else {
                XCTAssertEqual(dict["categories"], "010")
            }
        }

        let json = """
        {
          "data": [
            {
              "id": "qr5wxq",
              "url": "https://wallhaven.cc/w/qr5wxq",
              "short_url": "https://whvn.cc/qr5wxq",
              "category": "anime",
              "resolution": "3840x2160",
              "dimension_x": 3840,
              "dimension_y": 2160,
              "file_type": "image/jpeg",
              "path": "https://w.wallhaven.cc/full/qr/wallhaven-qr5wxq.jpg"
            },
            {
              "id": "yqwkgx",
              "url": "https://wallhaven.cc/w/yqwkgx",
              "category": "general",
              "resolution": "2560x1440",
              "dimension_x": 2560,
              "dimension_y": 1440,
              "file_type": "image/png",
              "path": "https://w.wallhaven.cc/full/yq/wallhaven-yqwkgx.png"
            }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(WallhavenResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.data.count, 2)

        let item4K = decoded.data[0].toWallpaperItem(channel: .anime)
        XCTAssertEqual(item4K.id, "wh-qr5wxq")
        XCTAssertEqual(item4K.badge, "4K")
        XCTAssertEqual(item4K.title, "动漫 · 3840x2160")
        XCTAssertEqual(item4K.infoURL?.absoluteString, "https://whvn.cc/qr5wxq")
        XCTAssertEqual(item4K.primaryURL?.absoluteString, "https://w.wallhaven.cc/full/qr/wallhaven-qr5wxq.jpg")

        let item2K = decoded.data[1].toWallpaperItem(channel: .gaming)
        XCTAssertEqual(item2K.badge, "2K")
        XCTAssertEqual(item2K.infoURL?.absoluteString, "https://wallhaven.cc/w/yqwkgx")
    }

    func testPoetryLibraryDeterministicSelectionAndIntegrity() {
        XCTAssertGreaterThanOrEqual(PoetryLibrary.all.count, 30)
        let ids = Set(PoetryLibrary.all.map(\.id))
        XCTAssertEqual(ids.count, PoetryLibrary.all.count)
        for quote in PoetryLibrary.all {
            XCTAssertFalse(quote.lines.isEmpty)
            XCTAssertFalse(quote.singleLineText.isEmpty)
            XCTAssertFalse(quote.source.isEmpty)
        }

        let first = PoetryLibrary.quote(forDateKey: "20261222", offset: 0)
        let same = PoetryLibrary.quote(forDateKey: "20261222", offset: 0)
        XCTAssertEqual(first, same)

        let next = PoetryLibrary.quote(forDateKey: "20261222", offset: 1)
        XCTAssertNotEqual(first, next)

        let wrapped = PoetryLibrary.quote(forDateKey: "20261222", offset: PoetryLibrary.all.count)
        XCTAssertEqual(first, wrapped)

        let negWrapped = PoetryLibrary.quote(forDateKey: "20261222", offset: -PoetryLibrary.all.count)
        XCTAssertEqual(first, negWrapped)
    }

    func testPoetryOverlayRendererProducesValidImage() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("dayframe-render-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let width = 640
        let height = 360
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.20, green: 0.35, blue: 0.55, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let srcCG = try XCTUnwrap(ctx.makeImage())

        let srcURL = tempDir.appendingPathComponent("source.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, srcCG, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let renderedData = try PoetryOverlayRenderer.render(
            sourceImageURL: srcURL,
            quote: PoetryLibrary.all[0]
        )
        XCTAssertTrue(BingClient.isValidImageData(renderedData))
        XCTAssertEqual(BingClient.imageExtension(for: renderedData), "jpg")

        let outSource = try XCTUnwrap(CGImageSourceCreateWithData(renderedData as CFData, nil))
        let outCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(outSource, 0, nil))
        XCTAssertEqual(outCG.width, width)
        XCTAssertEqual(outCG.height, height)
    }

    func testPoetryOverlayRendererCropsToTargetAspectRatio() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("dayframe-aspect-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let width = 1600
        let height = 900
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.24, blue: 0.38, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let srcCG = try XCTUnwrap(ctx.makeImage())

        let srcURL = tempDir.appendingPathComponent("source.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(srcURL as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, srcCG, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let macbookRatio: CGFloat = 1728.0 / 1117.0
        XCTAssertEqual(PoetryOverlayRenderer.aspectTag(for: macbookRatio), "ar155")
        let macbookData = try PoetryOverlayRenderer.render(
            sourceImageURL: srcURL,
            quote: PoetryLibrary.all[15],
            targetAspectRatio: macbookRatio
        )
        let macbookCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(macbookData as CFData, nil)), 0, nil))
        XCTAssertEqual(macbookCG.width, 1392)
        XCTAssertEqual(macbookCG.height, 900)

        let ultrawideRatio: CGFloat = 3440.0 / 1440.0
        XCTAssertEqual(PoetryOverlayRenderer.aspectTag(for: ultrawideRatio), "ar239")
        let ultrawideData = try PoetryOverlayRenderer.render(
            sourceImageURL: srcURL,
            quote: PoetryLibrary.all[15],
            targetAspectRatio: ultrawideRatio
        )
        let ultrawideCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(ultrawideData as CFData, nil)), 0, nil))
        XCTAssertEqual(ultrawideCG.width, 1600)
        XCTAssertEqual(ultrawideCG.height, 670)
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

    func testPruneOldWallpapersHandlesWallhavenAndPoetryVariants() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("dayframe-multi-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!

        let store = WallpaperStore(directoryURL: tempDir, retentionDays: 7)
        let payload = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x33, count: 2048)

        _ = try store.saveImageData(payload, prefix: "bing", dateKey: "20261214", suffix: "poem-q01", fileExtension: "jpg")
        _ = try store.saveImageData(payload, prefix: "wh", dateKey: "20261214", suffix: "abc123", fileExtension: "png")

        _ = try store.saveImageData(payload, prefix: "bing", dateKey: "20261221", suffix: nil, fileExtension: "jpg")
        let keptPoem155 = try store.saveImageData(payload, prefix: "bing", dateKey: "20261221", suffix: "poem-q01-ar155", fileExtension: "jpg")
        let keptPoem178 = try store.saveImageData(payload, prefix: "bing", dateKey: "20261221", suffix: "poem-q01-ar178", fileExtension: "jpg")
        _ = try store.saveImageData(payload, prefix: "bing", dateKey: "20261221", suffix: "poem-q02-ar155", fileExtension: "jpg")
        _ = try store.saveImageData(payload, prefix: "bing", dateKey: "20261221", suffix: "poem-q01", fileExtension: "jpg")
        let keptWH = try store.saveImageData(payload, prefix: "wh", dateKey: "20261221", suffix: "xyz789", fileExtension: "png")

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 18))!
        XCTAssertEqual(store.existingWallhavenFileURL(wallhavenID: "xyz789", now: now, calendar: calendar)?.standardizedFileURL, keptWH.standardizedFileURL)
        XCTAssertNil(store.existingWallhavenFileURL(wallhavenID: "abc123", now: now, calendar: calendar))

        let removed = try store.pruneOldWallpapers(now: now, calendar: calendar)
        XCTAssertEqual(
            Set(removed.map(\.lastPathComponent)),
            Set(["bing-20261214-poem-q01.jpg", "wh-20261214-abc123.png"])
        )

        store.prunePoetryVariants(forDateKey: "20261221", keepingURLs: [keptPoem155, keptPoem178])
        let remaining = try fm.contentsOfDirectory(atPath: tempDir.path).sorted()
        XCTAssertEqual(
            remaining,
            [
                "bing-20261221-poem-q01-ar155.jpg",
                "bing-20261221-poem-q01-ar178.jpg",
                "bing-20261221.jpg",
                "wh-20261221-xyz789.png",
            ]
        )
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

    func testSemanticVersionParsingAndComparison() {
        XCTAssertEqual(SemanticVersion("v1.2.0"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(SemanticVersion("1.2"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(SemanticVersion("V2.3.4-beta.1+build7"), SemanticVersion(major: 2, minor: 3, patch: 4))
        XCTAssertLessThan(SemanticVersion("1.2.0")!, SemanticVersion("1.10.0")!)
        XCTAssertLessThan(SemanticVersion("1.2.0")!, SemanticVersion("1.2.1")!)
        XCTAssertNil(SemanticVersion(""))
        XCTAssertNil(SemanticVersion("v1"))
        XCTAssertNil(SemanticVersion("1.a.0"))
        XCTAssertNil(SemanticVersion("1.2.3.4"))
    }

    func testUpdateClientEvaluateAndChecksumParsing() throws {
        let validDigest = String(repeating: "a", count: 64)
        let json = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/ibreez3/dayframe/releases/tag/v1.2.0",
          "assets": [
            {
              "name": "Dayframe-1.2.0-macos-universal.dmg",
              "browser_download_url": "https://github.com/ibreez3/dayframe/releases/download/v1.2.0/Dayframe-1.2.0-macos-universal.dmg",
              "digest": "sha256:\(validDigest)"
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/ibreez3/dayframe/releases/download/v1.2.0/SHA256SUMS.txt"
            }
          ]
        }
        """

        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        let available = try UpdateClient.evaluate(release: release, currentVersion: "1.1.0")
        guard case let .updateAvailable(update) = available else {
            return XCTFail("Expected updateAvailable, got \(available)")
        }
        XCTAssertEqual(update.version, "1.2.0")
        XCTAssertEqual(update.tagName, "v1.2.0")
        XCTAssertEqual(update.dmgName, "Dayframe-1.2.0-macos-universal.dmg")
        XCTAssertEqual(update.expectedSHA256, validDigest)
        XCTAssertEqual(
            update.checksumURL?.absoluteString,
            "https://github.com/ibreez3/dayframe/releases/download/v1.2.0/SHA256SUMS.txt"
        )

        let upToDate = try UpdateClient.evaluate(release: release, currentVersion: "1.2.0")
        XCTAssertEqual(upToDate, .upToDate(currentVersion: "1.2.0", latestVersion: "1.2.0"))

        let sumsText = """
        \(String(repeating: "b", count: 64))  other.dmg
        \(validDigest) *Dayframe-1.2.0-macos-universal.dmg
        """
        XCTAssertEqual(
            UpdateClient.parseSHA256(from: sumsText, matchingFilename: "Dayframe-1.2.0-macos-universal.dmg"),
            validDigest
        )

        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("dayframe-sha-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempFile) }
        try Data("hello dayframe".utf8).write(to: tempFile)
        XCTAssertEqual(
            try UpdateClient.sha256Hex(of: tempFile),
            "aabfe22044cf940118a59e4969715b6eaeea0b87417a2d718b8ac00aa1d42707"
        )
    }
}
