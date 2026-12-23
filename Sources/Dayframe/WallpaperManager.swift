import AppKit
import DayframeCore
import Foundation
import Network
import ServiceManagement

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(String)
    case available(ReleaseUpdate)
    case installing(String)
    case failed(String)
}

@MainActor
final class WallpaperManager: ObservableObject {
    static let shared = WallpaperManager()

    private static let lastAutoAppliedDateDefaultsKey = "lastAutoAppliedDateKey"
    private static let selectedChannelDefaultsKey = "selectedChannel"
    private static let poetryOverlayDefaultsKey = "poetryOverlayEnabled"
    private static let poetryOffsetDefaultsKey = "poetryQuoteOffset"

    @Published private(set) var selectedChannel: WallpaperChannel
    @Published private(set) var poetryOverlayEnabled: Bool
    @Published private(set) var currentQuote: PoetryQuote
    @Published private(set) var wallpapers: [WallpaperItem] = []
    @Published private(set) var activeWallpaper: WallpaperItem?
    @Published private(set) var activeImageURL: URL?
    @Published private(set) var previewImage: NSImage?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: String?
    @Published private(set) var cacheStats = CacheStats(fileCount: 0, totalBytes: 0)
    @Published private(set) var launchAtLogin = false
    @Published private(set) var updateStatus: UpdateStatus = .idle

    private let bingClient = BingClient()
    private let wallhavenClient = WallhavenClient()
    private let updateClient = UpdateClient()
    private let store = WallpaperStore(retentionDays: 7)

    var currentAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2.1"
    }

    var isUpdating: Bool {
        switch updateStatus {
        case .checking, .installing:
            return true
        default:
            return false
        }
    }
    private let defaults = UserDefaults.standard
    private let networkQueue = DispatchQueue(label: "io.github.ibreez3.dayframe.network")

    private var didStart = false
    private var requestToken: Int = 0
    private var activeScreenImageURLs: [String: URL] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var hourlyTimer: Timer?
    private var pathMonitor: NWPathMonitor?

    var formattedCacheSummary: String {
        let sizeText = ByteCountFormatter.string(fromByteCount: cacheStats.totalBytes, countStyle: .file)
        return "已缓存 \(cacheStats.fileCount) 张 · \(sizeText)（仅保留 7 天）"
    }

    private var lastAutoAppliedDateKey: String? {
        get { defaults.string(forKey: Self.lastAutoAppliedDateDefaultsKey) }
        set { defaults.set(newValue, forKey: Self.lastAutoAppliedDateDefaultsKey) }
    }

    private var poetryQuoteOffset: Int {
        get { defaults.integer(forKey: Self.poetryOffsetDefaultsKey) }
        set { defaults.set(newValue, forKey: Self.poetryOffsetDefaultsKey) }
    }

    private init() {
        let savedChannel = defaults.string(forKey: Self.selectedChannelDefaultsKey)
            .flatMap(WallpaperChannel.init(rawValue:)) ?? .bing
        let savedPoetryEnabled = defaults.bool(forKey: Self.poetryOverlayDefaultsKey)
        let savedOffset = defaults.integer(forKey: Self.poetryOffsetDefaultsKey)

        self.selectedChannel = savedChannel
        self.poetryOverlayEnabled = savedPoetryEnabled
        self.currentQuote = PoetryLibrary.quote(
            forDateKey: WallpaperStore.dateKey(from: Date()),
            offset: savedOffset
        )
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        syncLaunchAtLoginState()
        pruneAndRefreshCacheStats()

        let wsCenter = NSWorkspace.shared.notificationCenter
        wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshIfNeeded(force: false)
            }
        }

        spaceObserver = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncActiveWallpaperToCurrentSpace()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.handleScreenParametersChanged()
            }
        }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let todayKey = WallpaperStore.dateKey(from: Date())
                if self.lastAutoAppliedDateKey != todayKey || self.wallpapers.isEmpty {
                    await self.refreshIfNeeded(force: false)
                }
            }
        }
        monitor.start(queue: networkQueue)
        pathMonitor = monitor

        let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshIfNeeded(force: false)
            }
        }
        timer.tolerance = 300
        hourlyTimer = timer

        Task {
            await self.refresh(forceApply: true)
        }
    }

    func switchChannel(to channel: WallpaperChannel) async {
        if channel == selectedChannel && !wallpapers.isEmpty {
            return
        }
        selectedChannel = channel
        defaults.set(channel.rawValue, forKey: Self.selectedChannelDefaultsKey)
        lastError = nil
        wallpapers = []
        await refresh(forceApply: true)
    }

    func refreshIfNeeded(force: Bool) async {
        pruneAndRefreshCacheStats()
        let todayKey = WallpaperStore.dateKey(from: Date())
        if force || lastAutoAppliedDateKey != todayKey || activeImageURL == nil {
            await refresh(forceApply: true)
        }
    }

    func refresh(forceApply: Bool) async {
        requestToken += 1
        let token = requestToken
        let targetChannel = selectedChannel

        isRefreshing = true
        defer {
            if requestToken == token {
                isRefreshing = false
            }
        }

        pruneAndRefreshCacheStats()
        do {
            let now = Date()
            let list: [WallpaperItem]
            let targetItem: WallpaperItem

            if targetChannel == .bing {
                let images = try await bingClient.fetchWallpapers(count: 7, market: "zh-CN")
                let retained = images.filter { store.isWithinRetention(dateKey: $0.enddate, now: now) }
                let chosen = retained.isEmpty ? [images[0]] : retained
                list = chosen.map { $0.toWallpaperItem() }
                targetItem = list[0]
            } else {
                list = try await wallhavenClient.fetchWallpapers(channel: targetChannel, limit: 7)
                let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: now) ?? 1
                targetItem = list[(dayOfYear - 1) % list.count]
            }

            guard requestToken == token && selectedChannel == targetChannel else { return }
            wallpapers = list
            lastError = nil

            let needsApply = forceApply
                || activeWallpaper?.channel != targetChannel
                || lastAutoAppliedDateKey != WallpaperStore.dateKey(from: now)
            if needsApply {
                await applyWallpaper(targetItem, markAsAutoApplied: true, token: token)
            }
        } catch {
            guard requestToken == token else { return }
            lastError = "刷新失败：\(error.localizedDescription)"
        }
        pruneAndRefreshCacheStats()
    }

    func selectWallpaper(_ item: WallpaperItem, markAsAutoApplied: Bool = false) async {
        requestToken += 1
        let token = requestToken
        isRefreshing = true
        defer {
            if requestToken == token {
                isRefreshing = false
            }
        }

        await applyWallpaper(item, markAsAutoApplied: markAsAutoApplied, token: token)
        pruneAndRefreshCacheStats()
    }

    func setPoetryOverlayEnabled(_ enabled: Bool) async {
        poetryOverlayEnabled = enabled
        defaults.set(enabled, forKey: Self.poetryOverlayDefaultsKey)

        guard selectedChannel == .bing, let active = activeWallpaper, active.channel == .bing else {
            return
        }
        if !enabled {
            store.prunePoetryVariants(forDateKey: active.cacheToken, keepingURL: nil)
        }
        await selectWallpaper(active, markAsAutoApplied: false)
    }

    func cycleNextPoetryQuote() async {
        poetryQuoteOffset += 1
        guard selectedChannel == .bing, poetryOverlayEnabled, let active = activeWallpaper, active.channel == .bing else {
            currentQuote = PoetryLibrary.quote(
                forDateKey: WallpaperStore.dateKey(from: Date()),
                offset: poetryQuoteOffset
            )
            return
        }
        await selectWallpaper(active, markAsAutoApplied: false)
    }

    private func applyWallpaper(_ item: WallpaperItem, markAsAutoApplied: Bool, token: Int) async {
        do {
            let previewURL: URL
            if item.channel == .bing {
                let rawURL: URL
                if let existing = store.existingFileURL(forDateKey: item.cacheToken) {
                    rawURL = existing
                } else {
                    let bingImage = BingImage(
                        startdate: item.cacheToken,
                        enddate: item.cacheToken,
                        url: item.fallbackURL?.absoluteString ?? "",
                        urlbase: item.primaryURL?.absoluteString.replacingOccurrences(of: "_UHD.jpg", with: "") ?? "",
                        copyright: item.subtitle,
                        copyrightlink: item.infoURL?.absoluteString,
                        title: item.title
                    )
                    let data = try await bingClient.downloadImageData(for: bingImage)
                    guard requestToken == token else { return }
                    rawURL = try store.saveImageData(data, dateKey: item.cacheToken)
                }

                let quote = PoetryLibrary.quote(forDateKey: item.cacheToken, offset: poetryQuoteOffset)
                guard requestToken == token else { return }
                currentQuote = quote

                if poetryOverlayEnabled {
                    let screens = NSScreen.screens
                    var uniqueTargets: [(tag: String, ratio: CGFloat)] = []
                    var seenTags: Set<String> = []
                    for screen in screens {
                        let ratio = Self.aspectRatio(for: screen)
                        let tag = PoetryOverlayRenderer.aspectTag(for: ratio)
                        if seenTags.insert(tag).inserted {
                            uniqueTargets.append((tag, ratio))
                        }
                    }
                    if uniqueTargets.isEmpty {
                        let fallbackRatio: CGFloat = 16.0 / 9.0
                        uniqueTargets.append((PoetryOverlayRenderer.aspectTag(for: fallbackRatio), fallbackRatio))
                    }

                    var urlsByTag: [String: URL] = [:]
                    for target in uniqueTargets {
                        let suffix = "poem-\(quote.id)-\(target.tag)"
                        let renderedURL: URL
                        if let cachedRender = store.existingFileURL(
                            prefix: "bing",
                            dateKey: item.cacheToken,
                            suffix: suffix,
                            fileExtension: "jpg"
                        ) {
                            renderedURL = cachedRender
                        } else {
                            let renderedData = try PoetryOverlayRenderer.render(
                                sourceImageURL: rawURL,
                                quote: quote,
                                targetAspectRatio: target.ratio
                            )
                            renderedURL = try store.saveImageData(
                                renderedData,
                                prefix: "bing",
                                dateKey: item.cacheToken,
                                suffix: suffix,
                                fileExtension: "jpg"
                            )
                        }
                        urlsByTag[target.tag] = renderedURL
                    }

                    store.prunePoetryVariants(forDateKey: item.cacheToken, keepingURLs: Set(urlsByTag.values))
                    guard requestToken == token else { return }

                    var firstError: Error?
                    for screen in screens {
                        let tag = PoetryOverlayRenderer.aspectTag(for: Self.aspectRatio(for: screen))
                        guard let screenURL = urlsByTag[tag] else { continue }
                        do {
                            try setDesktopWallpaper(url: screenURL, screens: [screen])
                        } catch {
                            if firstError == nil {
                                firstError = error
                            }
                        }
                    }
                    if let firstError {
                        throw firstError
                    }

                    activeScreenImageURLs = urlsByTag
                    let mainTag = NSScreen.main.map { PoetryOverlayRenderer.aspectTag(for: Self.aspectRatio(for: $0)) }
                    previewURL = mainTag.flatMap { urlsByTag[$0] } ?? urlsByTag.values.first!
                } else {
                    activeScreenImageURLs = [:]
                    try setDesktopWallpaper(url: rawURL)
                    previewURL = rawURL
                }
            } else {
                let finalURL: URL
                if let existing = store.existingWallhavenFileURL(wallhavenID: item.cacheToken) {
                    finalURL = existing
                } else {
                    let (data, ext) = try await wallhavenClient.downloadImageData(for: item)
                    guard requestToken == token else { return }
                    let todayKey = WallpaperStore.dateKey(from: Date())
                    finalURL = try store.saveImageData(
                        data,
                        prefix: "wh",
                        dateKey: todayKey,
                        suffix: item.cacheToken,
                        fileExtension: ext
                    )
                }
                guard requestToken == token else { return }
                activeScreenImageURLs = [:]
                try setDesktopWallpaper(url: finalURL)
                previewURL = finalURL
            }

            guard requestToken == token else { return }
            activeWallpaper = item
            activeImageURL = previewURL
            previewImage = NSImage(contentsOf: previewURL)
            lastError = nil
            if markAsAutoApplied {
                lastAutoAppliedDateKey = WallpaperStore.dateKey(from: Date())
            }
        } catch {
            guard requestToken == token else { return }
            lastError = "设置壁纸失败：\(error.localizedDescription)"
        }
    }

    private static func aspectRatio(for screen: NSScreen) -> CGFloat {
        let size = screen.frame.size
        return size.width / max(1.0, size.height)
    }

    private func setDesktopWallpaper(url: URL, screens: [NSScreen] = NSScreen.screens) throws {
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
        ]
        var firstError: Error?
        for screen in screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }
        if let firstError {
            throw firstError
        }
    }

    private func handleScreenParametersChanged() async {
        guard !isRefreshing, let active = activeWallpaper else { return }
        if active.channel == .bing && poetryOverlayEnabled {
            let needsRender = NSScreen.screens.contains { screen in
                let tag = PoetryOverlayRenderer.aspectTag(for: Self.aspectRatio(for: screen))
                guard let existingURL = activeScreenImageURLs[tag] else { return true }
                return !FileManager.default.fileExists(atPath: existingURL.path)
            }
            if needsRender {
                await selectWallpaper(active, markAsAutoApplied: false)
                return
            }
        }
        syncActiveWallpaperToCurrentSpace()
    }

    func syncActiveWallpaperToCurrentSpace() {
        if activeWallpaper?.channel == .bing && poetryOverlayEnabled && !activeScreenImageURLs.isEmpty {
            for screen in NSScreen.screens {
                let tag = PoetryOverlayRenderer.aspectTag(for: Self.aspectRatio(for: screen))
                guard let expected = activeScreenImageURLs[tag] ?? activeImageURL,
                      FileManager.default.fileExists(atPath: expected.path)
                else {
                    continue
                }
                if NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL != expected.standardizedFileURL {
                    try? setDesktopWallpaper(url: expected, screens: [screen])
                }
            }
            return
        }

        guard let url = activeImageURL,
              FileManager.default.fileExists(atPath: url.path)
        else {
            return
        }
        let target = url.standardizedFileURL
        let staleScreens = NSScreen.screens.filter { screen in
            NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL != target
        }
        guard !staleScreens.isEmpty else { return }
        try? setDesktopWallpaper(url: url, screens: staleScreens)
    }

    func openCacheFolder() {
        do {
            try store.ensureDirectory()
            NSWorkspace.shared.open(store.directoryURL)
        } catch {
            lastError = "无法打开缓存目录：\(error.localizedDescription)"
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = "开机自启设置失败：\(error.localizedDescription)"
        }
        syncLaunchAtLoginState()
    }

    func syncLaunchAtLoginState() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func checkForUpdates() async {
        guard !isUpdating else { return }
        updateStatus = .checking
        do {
            let result = try await updateClient.checkForUpdate(currentVersion: currentAppVersion)
            switch result {
            case let .upToDate(_, latest):
                updateStatus = .upToDate(latest)
            case let .updateAvailable(update):
                updateStatus = .available(update)
            }
        } catch {
            updateStatus = .failed(error.localizedDescription)
        }
    }

    func installAvailableUpdate() async {
        guard case let .available(update) = updateStatus else { return }
        let targetAppURL = Bundle.main.bundleURL
        do {
            try AppUpdater.validateInstallTarget(targetAppURL)
            updateStatus = .installing("正在准备更新...")
            let staged = try await AppUpdater.downloadAndStage(
                update: update,
                client: updateClient
            ) { [weak self] message in
                self?.updateStatus = .installing(message)
            }
            try AppUpdater.launchReplaceAndRestart(
                stagedAppURL: staged.stagedAppURL,
                targetAppURL: targetAppURL,
                tempRootURL: staged.tempRootURL
            )
            updateStatus = .installing("正在重启应用...")
            NSApp.terminate(nil)
        } catch {
            updateStatus = .failed(error.localizedDescription)
        }
    }

    func openReleasesPage() {
        NSWorkspace.shared.open(UpdateClient.releasesPageURL)
    }

    private func pruneAndRefreshCacheStats() {
        do {
            try store.pruneOldWallpapers()
        } catch {
            lastError = "清理旧壁纸失败：\(error.localizedDescription)"
        }
        cacheStats = store.cacheStats()
    }
}
