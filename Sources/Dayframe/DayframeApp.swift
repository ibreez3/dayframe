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
            previewSection

            if let active = manager.activeWallpaper {
                infoSection(for: active)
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

            Toggle(
                "开机自启",
                isOn: Binding(
                    get: { manager.launchAtLogin },
                    set: { manager.setLaunchAtLogin($0) }
                )
            )
            .toggleStyle(.checkbox)
            .font(.callout)

            HStack(spacing: 8) {
                Button("立即更新") {
                    Task { await manager.refresh(forceApplyToday: true) }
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
        .frame(width: 320)
    }

    private var previewSection: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.14))

            if let image = manager.previewImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: 166)
                    .clipped()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text(manager.isRefreshing ? "正在获取今日壁纸..." : "暂无预览")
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
        .frame(height: 166)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func infoSection(for image: BingImage) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(image.displayTitle)
                .font(.headline)
                .lineLimit(1)

            if let infoURL = image.infoURL {
                Button {
                    NSWorkspace.shared.open(infoURL)
                } label: {
                    Text(image.copyright)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .buttonStyle(.plain)
                .help("在浏览器中查看拍摄地详情")
            } else {
                Text(image.copyright)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private var recentListSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("最近 7 天")
                .font(.caption)
                .foregroundColor(.secondary)

            if manager.wallpapers.isEmpty {
                Text("等待加载壁纸列表...")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            } else {
                let todayKey = WallpaperStore.dateKey(from: Date())
                ForEach(manager.wallpapers) { item in
                    let isActive = manager.activeWallpaper?.id == item.id
                    let labelDate = item.enddate == todayKey ? "今天" : item.displayDate
                    Button {
                        Task { await manager.selectWallpaper(item) }
                    } label: {
                        HStack(spacing: 8) {
                            Text(labelDate)
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 40, alignment: .leading)

                            Text(item.displayTitle)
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
}
