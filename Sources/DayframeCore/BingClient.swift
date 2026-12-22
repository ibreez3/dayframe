import Foundation

public struct BingResponse: Decodable, Sendable {
    public let images: [BingImage]
}

public struct BingImage: Decodable, Identifiable, Equatable, Sendable {
    public let startdate: String
    public let enddate: String
    public let url: String
    public let urlbase: String
    public let copyright: String
    public let copyrightlink: String?
    public let title: String

    public init(
        startdate: String,
        enddate: String,
        url: String,
        urlbase: String,
        copyright: String,
        copyrightlink: String? = nil,
        title: String
    ) {
        self.startdate = startdate
        self.enddate = enddate
        self.url = url
        self.urlbase = urlbase
        self.copyright = copyright
        self.copyrightlink = copyrightlink
        self.title = title
    }

    public var id: String { enddate }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let parenRange = copyright.range(of: " (") {
            let prefix = String(copyright[..<parenRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty {
                return prefix
            }
        }
        return copyright
    }

    public var displayDate: String {
        guard enddate.count == 8, enddate.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return enddate
        }
        let monthStart = enddate.index(enddate.startIndex, offsetBy: 4)
        let dayStart = enddate.index(enddate.startIndex, offsetBy: 6)
        return "\(enddate[monthStart..<dayStart])-\(enddate[dayStart...])"
    }

    public var uhdURL: URL? {
        if urlbase.hasPrefix("http://") || urlbase.hasPrefix("https://") {
            return URL(string: "\(urlbase)_UHD.jpg")
        }
        return URL(string: "https://www.bing.com\(urlbase)_UHD.jpg")
    }

    public var fallbackURL: URL? {
        if url.hasPrefix("http://") || url.hasPrefix("https://") {
            return URL(string: url)
        }
        return URL(string: "https://www.bing.com\(url)")
    }

    public var infoURL: URL? {
        guard let copyrightlink, let parsed = URL(string: copyrightlink),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http"
        else {
            return nil
        }
        return parsed
    }

    public func toWallpaperItem() -> WallpaperItem {
        WallpaperItem(
            id: "bing-\(enddate)",
            channel: .bing,
            cacheToken: enddate,
            title: displayTitle,
            subtitle: copyright,
            badge: displayDate,
            primaryURL: uhdURL,
            fallbackURL: fallbackURL,
            infoURL: infoURL,
            bingEndDate: enddate
        )
    }
}

public enum BingClientError: LocalizedError, Sendable {
    case invalidURL
    case httpError(Int)
    case invalidImageData
    case emptyFeed

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "必应壁纸地址无效。"
        case let .httpError(code):
            return "请求必应壁纸失败（HTTP \(code)）。"
        case .invalidImageData:
            return "下载到的壁纸数据不是有效的图片。"
        case .emptyFeed:
            return "必应未返回任何可用壁纸。"
        }
    }
}

public struct BingClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchWallpapers(count: Int = 7, market: String = "zh-CN") async throws -> [BingImage] {
        var components = URLComponents(string: "https://www.bing.com/HPImageArchive.aspx")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "js"),
            URLQueryItem(name: "idx", value: "0"),
            URLQueryItem(name: "n", value: String(max(1, count))),
            URLQueryItem(name: "mkt", value: market),
        ]
        guard let url = components?.url else {
            throw BingClientError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw BingClientError.httpError(-1)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw BingClientError.httpError(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(BingResponse.self, from: data)
        guard !decoded.images.isEmpty else {
            throw BingClientError.emptyFeed
        }
        return decoded.images
    }

    public func downloadImageData(for image: BingImage) async throws -> Data {
        var lastError: Error = BingClientError.invalidURL
        for candidate in [image.uhdURL, image.fallbackURL].compactMap({ $0 }) {
            do {
                let (data, response) = try await session.data(from: candidate)
                guard let http = response as? HTTPURLResponse else {
                    lastError = BingClientError.httpError(-1)
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    lastError = BingClientError.httpError(http.statusCode)
                    continue
                }
                guard Self.isValidImageData(data) else {
                    lastError = BingClientError.invalidImageData
                    continue
                }
                return data
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public static func isValidImageData(_ data: Data) -> Bool {
        guard data.count >= 1024 else { return false }
        let bytes = [UInt8](data.prefix(12))
        // JPEG: FF D8 FF
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            return true
        }
        // PNG: 89 50 4E 47
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            return true
        }
        // WebP: RIFF....WEBP
        if bytes.count >= 12
            && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46
            && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50
        {
            return true
        }
        return false
    }

    public static func imageExtension(for data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            return "png"
        }
        if bytes.count >= 12
            && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46
            && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50
        {
            return "webp"
        }
        return "jpg"
    }
}
