<p align="center">
  <img src="Assets/AppIcon.png" width="96" alt="Dayframe icon" />
</p>

<h1 align="center">Dayframe</h1>

<p align="center">极简原生 macOS 菜单栏应用 —— 只做一件事：下载并展示必应每日 4K 壁纸。</p>

## 特性

- **4K UHD 原图优先**：拉取必应 `zh-CN` 每日壁纸，优先下载 `_UHD.jpg` 原图，失败时自动回退至默认分辨率。
- **严格 7 天自动清理**：壁纸按 `bing-YYYYMMDD.jpg` 缓存于 `~/Library/Application Support/Dayframe/Wallpapers/`，仅保留最近 7 个自然日（含今天 + 过去 6 天）。每次启动、唤醒、刷新、切换和每小时检查都会自动删除 7 天前的旧壁纸、残留 `.tmp`/`.part` 及过期文件。
- **多屏与桌面空间同步**：自动应用到所有内置/外接显示器，并在切换 Spaces 后补齐未更新的屏幕。
- **轻量常驻与自动刷新**：无 Dock 图标（`LSUIElement`），零第三方依赖；监听系统唤醒（`didWakeNotification`）、网络恢复（`NWPathMonitor`）和每小时定时器。
- **原生菜单栏交互**：支持 16:9 预览、查看并点击打开拍摄地详情、快速切换最近 7 天壁纸、查看缓存占用、打开缓存目录与原生 `SMAppService` 开机自启。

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

推送形如 `v1.0.0` 的标签或手动触发 **Release macOS DMG** 工作流，GitHub Actions 会自动在 `macos-15` Runner 上运行测试、构建 Universal `.dmg`（ad-hoc 签名）、生成 `SHA256SUMS.txt` 并发布 Release。
