import AppKit
import DayframeCore
import Foundation
import Network
import ServiceManagement

@MainActor
final class WallpaperManager: ObservableObject {
    static let shared = WallpaperManager()

    private static let lastAutoAppliedDateDefaultsKey = "lastAutoAppliedDateKey"

    @Published private(set) var wallpapers: [BingImage] = []
    @Published private(set) var activeWallpaper: BingImage?
    @Published private(set) var activeImageURL: URL?
    @Published private(set) var previewImage: NSImage?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: String?
    @Published private(set) var cacheStats = CacheStats(fileCount: 0, totalBytes: 0)
    @Published private(set) var launchAtLogin = false

    private let client = BingClient()
    private let store = WallpaperStore(retentionDays: 7)
    private let defaults = UserDefaults.standard
    private let networkQueue = DispatchQueue(label: "io.github.ibreez3.dayframe.network")

    private var didStart = false
    private var wakeObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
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

    private init() {}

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
            await self.refresh(forceApplyToday: true)
        }
    }

    func refreshIfNeeded(force: Bool) async {
        pruneAndRefreshCacheStats()
        let todayKey = WallpaperStore.dateKey(from: Date())
        if force || lastAutoAppliedDateKey != todayKey || activeImageURL == nil {
            await refresh(forceApplyToday: true)
        }
    }

    func refresh(forceApplyToday: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        pruneAndRefreshCacheStats()
        do {
            let images = try await client.fetchWallpapers(count: 7, market: "zh-CN")
            let now = Date()
            let retained = images.filter { store.isWithinRetention(dateKey: $0.enddate, now: now) }
            let list = retained.isEmpty ? [images[0]] : retained
            wallpapers = list
            lastError = nil

            let todayImage = list[0]
            let needsApply = forceApplyToday
                || activeWallpaper == nil
                || lastAutoAppliedDateKey != WallpaperStore.dateKey(from: now)
            if needsApply {
                await applyWallpaper(todayImage, markAsAutoApplied: true)
            }
        } catch {
            lastError = "刷新失败：\(error.localizedDescription)"
        }
        pruneAndRefreshCacheStats()
    }

    func selectWallpaper(_ image: BingImage, markAsAutoApplied: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        await applyWallpaper(image, markAsAutoApplied: markAsAutoApplied)
        pruneAndRefreshCacheStats()
    }

    private func applyWallpaper(_ image: BingImage, markAsAutoApplied: Bool) async {
        do {
            let fileURL: URL
            if let existing = store.existingFileURL(forDateKey: image.enddate) {
                fileURL = existing
            } else {
                let data = try await client.downloadImageData(for: image)
                fileURL = try store.saveImageData(data, dateKey: image.enddate)
            }

            try setDesktopWallpaper(url: fileURL)
            activeWallpaper = image
            activeImageURL = fileURL
            previewImage = NSImage(contentsOf: fileURL)
            lastError = nil
            if markAsAutoApplied {
                lastAutoAppliedDateKey = WallpaperStore.dateKey(from: Date())
            }
        } catch {
            lastError = "设置壁纸失败：\(error.localizedDescription)"
        }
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

    func syncActiveWallpaperToCurrentSpace() {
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

    private func pruneAndRefreshCacheStats() {
        do {
            try store.pruneOldWallpapers()
        } catch {
            lastError = "清理旧壁纸失败：\(error.localizedDescription)"
        }
        cacheStats = store.cacheStats()
    }
}
