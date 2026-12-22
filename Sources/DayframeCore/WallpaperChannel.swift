import Foundation

public enum WallpaperChannel: String, CaseIterable, Identifiable, Sendable {
    case bing
    case anime
    case gaming
    case minimal
    case scifi

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .bing: return "必应"
        case .anime: return "动漫"
        case .gaming: return "游戏"
        case .minimal: return "极简"
        case .scifi: return "科幻"
        }
    }

    public var fullTitle: String {
        switch self {
        case .bing: return "必应每日"
        case .anime: return "动漫精选"
        case .gaming: return "游戏世界"
        case .minimal: return "极简美学"
        case .scifi: return "科幻视界"
        }
    }

    public var isWallhaven: Bool {
        self != .bing
    }
}

public struct WallpaperItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let channel: WallpaperChannel
    public let cacheToken: String
    public let title: String
    public let subtitle: String
    public let badge: String
    public let primaryURL: URL?
    public let fallbackURL: URL?
    public let infoURL: URL?
    public let bingEndDate: String?

    public init(
        id: String,
        channel: WallpaperChannel,
        cacheToken: String,
        title: String,
        subtitle: String,
        badge: String,
        primaryURL: URL?,
        fallbackURL: URL? = nil,
        infoURL: URL? = nil,
        bingEndDate: String? = nil
    ) {
        self.id = id
        self.channel = channel
        self.cacheToken = cacheToken
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.primaryURL = primaryURL
        self.fallbackURL = fallbackURL
        self.infoURL = infoURL
        self.bingEndDate = bingEndDate
    }
}
