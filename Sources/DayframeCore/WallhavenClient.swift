import Foundation

public struct WallhavenResponse: Decodable, Sendable {
    public let data: [WallhavenWallpaper]
}

public struct WallhavenWallpaper: Decodable, Equatable, Sendable {
    public let id: String
    public let url: String
    public let short_url: String?
    public let category: String
    public let resolution: String
    public let dimension_x: Int
    public let dimension_y: Int
    public let file_type: String?
    public let path: String

    public init(
        id: String,
        url: String,
        short_url: String? = nil,
        category: String,
        resolution: String,
        dimension_x: Int,
        dimension_y: Int,
        file_type: String? = nil,
        path: String
    ) {
        self.id = id
        self.url = url
        self.short_url = short_url
        self.category = category
        self.resolution = resolution
        self.dimension_x = dimension_x
        self.dimension_y = dimension_y
        self.file_type = file_type
        self.path = path
    }

    public func toWallpaperItem(channel: WallpaperChannel) -> WallpaperItem {
        let infoCandidate = short_url ?? url
        let parsedInfoURL: URL? = {
            guard let parsed = URL(string: infoCandidate),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || scheme == "http"
            else {
                return nil
            }
            return parsed
        }()
        let badge = dimension_x >= 3840 ? "4K" : "2K"
        return WallpaperItem(
            id: "wh-\(id)",
            channel: channel,
            cacheToken: id,
            title: "\(channel.shortTitle) · \(resolution)",
            subtitle: "Wallhaven \(id.uppercased()) · \(resolution)",
            badge: badge,
            primaryURL: URL(string: path),
            fallbackURL: nil,
            infoURL: parsedInfoURL,
            bingEndDate: nil
        )
    }
}

public enum WallhavenClientError: LocalizedError, Sendable {
    case unsupportedChannel
    case invalidURL
    case rateLimited
    case httpError(Int)
    case emptyResults
    case invalidImageData

    public var errorDescription: String? {
        switch self {
        case .unsupportedChannel:
            return "当前频道不支持从 Wallhaven 获取。"
        case .invalidURL:
            return "Wallhaven 请求地址无效。"
        case .rateLimited:
            return "Wallhaven 请求过于频繁，请稍后再试。"
        case let .httpError(code):
            return "请求 Wallhaven 失败（HTTP \(code)）。"
        case .emptyResults:
            return "当前主题暂未返回可用壁纸。"
        case .invalidImageData:
            return "下载到的壁纸数据不是有效的图片。"
        }
    }
}

public struct WallhavenClient: Sendable {
    private static let userAgent = "Dayframe/1.1"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func searchURL(for channel: WallpaperChannel, page: Int = 1) -> URL? {
        guard channel.isWallhaven else { return nil }
        var components = URLComponents(string: "https://wallhaven.cc/api/v1/search")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "atleast", value: "2560x1440"),
            URLQueryItem(name: "ratios", value: "16x9,16x10"),
            URLQueryItem(name: "sorting", value: "toplist"),
            URLQueryItem(name: "page", value: String(max(1, page))),
        ]

        switch channel {
        case .anime:
            items.append(URLQueryItem(name: "categories", value: "010"))
            items.append(URLQueryItem(name: "topRange", value: "1w"))
        case .gaming:
            items.append(URLQueryItem(name: "q", value: "gaming"))
            items.append(URLQueryItem(name: "categories", value: "110"))
            items.append(URLQueryItem(name: "topRange", value: "1M"))
        case .minimal:
            items.append(URLQueryItem(name: "q", value: "minimalism"))
            items.append(URLQueryItem(name: "categories", value: "110"))
            items.append(URLQueryItem(name: "topRange", value: "1M"))
        case .scifi:
            items.append(URLQueryItem(name: "q", value: "sci-fi"))
            items.append(URLQueryItem(name: "categories", value: "110"))
            items.append(URLQueryItem(name: "topRange", value: "1M"))
        case .bing:
            return nil
        }

        components?.queryItems = items
        return components?.url
    }

    public func fetchWallpapers(channel: WallpaperChannel, limit: Int = 7) async throws -> [WallpaperItem] {
        guard let url = Self.searchURL(for: channel) else {
            throw WallhavenClientError.unsupportedChannel
        }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw WallhavenClientError.httpError(-1)
        }
        if http.statusCode == 429 {
            throw WallhavenClientError.rateLimited
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WallhavenClientError.httpError(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(WallhavenResponse.self, from: data)
        let mapped = decoded.data.prefix(max(1, limit)).map { $0.toWallpaperItem(channel: channel) }
        guard !mapped.isEmpty else {
            throw WallhavenClientError.emptyResults
        }
        return Array(mapped)
    }

    public func downloadImageData(for item: WallpaperItem) async throws -> (data: Data, fileExtension: String) {
        let candidates = [item.primaryURL, item.fallbackURL].compactMap { $0 }
        guard !candidates.isEmpty else {
            throw WallhavenClientError.invalidURL
        }

        var lastError: Error = WallhavenClientError.invalidURL
        for candidate in candidates {
            do {
                var request = URLRequest(url: candidate)
                request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastError = WallhavenClientError.httpError(-1)
                    continue
                }
                if http.statusCode == 429 {
                    lastError = WallhavenClientError.rateLimited
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    lastError = WallhavenClientError.httpError(http.statusCode)
                    continue
                }
                guard BingClient.isValidImageData(data) else {
                    lastError = WallhavenClientError.invalidImageData
                    continue
                }
                return (data, BingClient.imageExtension(for: data))
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
