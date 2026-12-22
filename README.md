<p align="center">
  <img src="Assets/AppIcon.png" width="96" alt="Dayframe icon" />
</p>

<h1 align="center">Dayframe</h1>

<p align="center">极简原生 macOS 菜单栏应用 —— 必应每日 4K 壁纸（支持教员诗词排版叠加）与 Wallhaven 4K 主题精选。</p>

## 特性

- **必应每日 4K UHD 原图**：自动拉取必应 `zh-CN` 每日壁纸，优先下载 `_UHD.jpg` 原图，失败时自动回退至默认分辨率，支持最近 7 天随时切换。
- **可选「教员诗词叠加」（离线原生排版）**：在「必应」频道开启后，使用 macOS 原生 `CoreGraphics` + 内置楷体/宋体（`STKaiti` / `STSong`），在原始 4K 分辨率左下角安全区叠加柔和渐变底衬、诗词正文与朱红印线落款，内置 36 句精校离线词句库，支持一键「换一句」。
- **Wallhaven 4K 横屏主题频道**：免 API Key，支持一键切换 **动漫 / 游戏 / 极简 / 科幻** 四大主题，严格筛选 `purity=100`、`16:9 / 16:10`、`≥ 2560×1440` 高分榜壁纸。
- **严格 7 天自动清理**：所有壁纸（必应原图、诗词叠加图、Wallhaven 主题图）统一缓存于 `~/Library/Application Support/Dayframe/Wallpapers/`，仅保留最近 7 个自然日。切换诗词时自动清理同日旧版本渲染图，避免重复占用磁盘。
- **多屏与桌面空间同步**：自动应用到所有内置/外接显示器，并在切换 Spaces 后补齐未更新的屏幕。
- **轻量常驻与自动刷新**：无 Dock 图标（`LSUIElement`），零第三方依赖；监听系统唤醒、网络恢复与每小时定时器，支持原生 `SMAppService` 开机自启。
- **内置检查更新**：菜单栏一键检查 GitHub 最新 Release，发现新版本后自动下载 Universal DMG、校验 SHA-256 与签名，并原子替换重启应用。

## 下载与安装

前往 [GitHub Releases](https://github.com/ibreez3/dayframe/releases) 下载最新的通用版安装包：

- `Dayframe-<version>-macos-universal.dmg`（同时支持 Apple Silicon M1–M4 与 Intel Mac，macOS 13.0+）

> **首次打开提示（ad-hoc 测试签名）**
> 当前版本使用临时测试签名（ad-hoc），未经 Apple Developer ID 公证。将 `Dayframe.app` 拖入「应用程序」后，若首次打开被 Gatekeeper 拦截，在终端执行一次：
> ```bash
> xattr -cr /Applications/Dayframe.app
> ```
> 或在「**系统设置 → 隐私与安全性 → 仍要打开**」中放行一次即可。

## 本地开发与打包

要求：macOS 13+、Swift 6+ 工具链。

```bash
# 运行单元测试
swift test

# 构建当前架构 .app 与 .dmg
./scripts/build-app.sh

# 构建 Universal (arm64 + x86_64) .app 与 .dmg
UNIVERSAL=1 BUILD_DMG=1 ./scripts/build-app.sh
```

打包产物位于 `dist/`，默认使用 ad-hoc 签名（可通过 `CODESIGN_IDENTITY` 覆盖）。

## 发布流程

推送形如 `v1.1.0` 的标签或手动触发 **Release macOS DMG** 工作流，GitHub Actions 会自动在 `macos-15` Runner 上运行测试、构建 Universal `.dmg`（ad-hoc 签名）、生成 `SHA256SUMS.txt` 并发布 Release。
