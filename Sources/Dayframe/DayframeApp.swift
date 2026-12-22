import AppKit
import DayframeCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        WallpaperManager.shared.start()
    }
}

@main
struct DayframeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager = WallpaperManager.shared

    var body: some Scene {
        MenuBarExtra("Dayframe", systemImage: "photo.on.rectangle.angled") {
            MenuBarContentView(manager: manager)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarContentView: View {
    @ObservedObject var manager: WallpaperManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            channelSelector

            previewSection

            if let active = manager.activeWallpaper {
                infoSection(for: active)
            }

            if manager.selectedChannel == .bing {
                poetrySection
            }

            if let error = manager.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            recentListSection

            Divider()

            Text(manager.formattedCacheSummary)
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Toggle(
                    "开机自启",
                    isOn: Binding(
                        get: { manager.launchAtLogin },
                        set: { manager.setLaunchAtLogin($0) }
                    )
                )
                .toggleStyle(.checkbox)
                .font(.callout)

                Spacer()

                Button("检查更新") {
                    Task { await manager.checkForUpdates() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(manager.isUpdating)
            }

            if manager.updateStatus != .idle {
                updateStatusSection
            }

            HStack(spacing: 8) {
                Button("立即更新") {
                    Task { await manager.refresh(forceApply: true) }
                }
                .disabled(manager.isRefreshing)

                Button("缓存目录") {
                    manager.openCacheFolder()
                }

                Spacer()

                Button("退出") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 340)
    }

    private var channelSelector: some View {
        HStack(spacing: 4) {
            ForEach(WallpaperChannel.allCases) { channel in
                let isSelected = manager.selectedChannel == channel
                Button {
                    Task { await manager.switchChannel(to: channel) }
                } label: {
                    Text(channel.shortTitle)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                        .foregroundColor(isSelected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var previewSection: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.14))

            if let image = manager.previewImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: 176)
                    .clipped()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text(manager.isRefreshing ? "正在获取\(manager.selectedChannel.fullTitle)..." : "暂无预览")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if manager.isRefreshing && manager.previewImage != nil {
                ProgressView()
                    .controlSize(.small)
                    .padding(6)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        .frame(height: 176)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func infoSection(for item: WallpaperItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .font(.headline)
                .lineLimit(1)

            if let infoURL = item.infoURL {
                Button {
                    NSWorkspace.shared.open(infoURL)
                } label: {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .buttonStyle(.plain)
                .help("在浏览器中查看壁纸详情")
            } else {
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private var poetrySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(
                    "教员诗词叠加",
                    isOn: Binding(
                        get: { manager.poetryOverlayEnabled },
                        set: { enabled in
                            Task { await manager.setPoetryOverlayEnabled(enabled) }
                        }
                    )
                )
                .toggleStyle(.checkbox)
                .font(.callout)

                Spacer()

                if manager.poetryOverlayEnabled {
                    Button("换一句") {
                        Task { await manager.cycleNextPoetryQuote() }
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(manager.isRefreshing)
                }
            }

            if manager.poetryOverlayEnabled {
                Text("「\(manager.currentQuote.singleLineText)」——《\(manager.currentQuote.source)》")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private var recentListSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(manager.selectedChannel == .bing ? "最近 7 天" : "\(manager.selectedChannel.fullTitle) · 4K 精选")
                .font(.caption)
                .foregroundColor(.secondary)

            if manager.wallpapers.isEmpty {
                Text(manager.isRefreshing ? "正在加载壁纸列表..." : "等待加载壁纸列表...")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            } else {
                let todayKey = WallpaperStore.dateKey(from: Date())
                ForEach(manager.wallpapers) { item in
                    let isActive = manager.activeWallpaper?.id == item.id
                    let labelBadge: String = {
                        if item.channel == .bing && item.bingEndDate == todayKey {
                            return "今天"
                        }
                        return item.badge
                    }()
                    Button {
                        Task { await manager.selectWallpaper(item) }
                    } label: {
                        HStack(spacing: 8) {
                            Text(labelBadge)
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 40, alignment: .leading)

                            Text(item.title)
                                .font(.callout)
                                .lineLimit(1)
                                .foregroundColor(.primary)

                            Spacer()

                            if isActive {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(
                            isActive ? Color.accentColor.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isRefreshing)
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusSection: some View {
        switch manager.updateStatus {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("正在检查更新...")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        case let .upToDate(version):
            Text("已是最新版本（v\(version)）")
                .font(.caption2)
                .foregroundColor(.secondary)
        case let .available(update):
            HStack(spacing: 8) {
                Text("发现新版本 v\(update.version)")
                    .font(.caption.weight(.medium))
                    .foregroundColor(.primary)
                Spacer()
                Button("立即更新") {
                    Task { await manager.installAvailableUpdate() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        case let .installing(step):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text(step)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        case let .failed(message):
            HStack(spacing: 6) {
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.red)
                    .lineLimit(2)
                Spacer()
                Button("手动下载") {
                    manager.openReleasesPage()
                }
                .buttonStyle(.link)
                .font(.caption2)
            }
        }
    }
}
