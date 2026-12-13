# AuraLiveTV (Apple TV / tvOS 聚合直播软件)

专为 **Apple TV (tvOS 16.0+)** 打造的聚合直播应用，对标 Angel Live 体验，采用原生 Swift / SwiftUI 开发，支持 Siri Remote 遥控器焦点导航与硬件解码播放。

## 核心功能

1. **四大直播平台聚合**
   - **哔哩哔哩（B站）**：推荐、全部分区、搜索、HLS-TS/fMP4 多画质与多线路、实时压缩二进制协议弹幕
   - **虎牙直播**：推荐、全部分区、搜索、动态防盗链签名、多画质（原画/蓝光/超清/高清）与多 CDN 线路（阿里云/腾讯云/华为云/火山云等）
   - **斗鱼直播**：推荐、全部分区、搜索、原生 `JavaScriptCore` 本地签名解析、多画质与多 CDN 线路、实时 STT 弹幕
   - **抖音直播**：推荐、热门分区、搜索/房间号直达、多清晰度与多节点 HLS 线路
2. **画质与播放线路无缝切换**
   - 播放中按遥控器 **确认键 / 方向键 / 播放暂停键** 呼出毛玻璃控制栏
   - 一键切换清晰度（原画 / 蓝光 / 超清 / 高清）和 CDN 线路，播流异常时支持一键切换下一条线路
3. **60fps 实时弹幕系统**
   - 防重叠多轨道滚动渲染
   - 支持遥控器实时调节：**开关、字号（小/中/大）、透明度（45%–100%）、显示区域（顶部1/4 / 上半屏 / 全屏）、滚动速度**
4. **收藏夹（关注列表）与观看历史**
   - 收藏主播自动刷新实时开播状态，开播房间自动置顶
   - 本地持久化 + `NSUbiquitousKeyValueStore`（iCloud Key-Value）同步支持
   - 自动记录观看历史，一键回看或清空
5. **房间号直达与自定义 Cookie**
   - 首页支持直接输入任意平台的房间号进入直播间
   - 设置页支持填入 B站 / 抖音 Cookie 以解锁更高清晰度或避免风控

---

## Windows 电脑如何云端打包并安装到自己的 Apple TV

你不需要 Mac，只需使用 GitHub Actions（免费 macOS 云端构建）打包 `.ipa`，然后从 Windows 安装到 Apple TV。

### 第一步：上传代码到 GitHub 并自动生成 `.ipa`

1. 在 GitHub 上创建一个新的仓库（公开或私有均可，例如 `AuraLiveTV`）。
2. 在 Windows PowerShell 中进入项目目录并推送代码：
   ```powershell
   cd C:\Users\December\.gemini\antigravity\scratch\AuraLiveTV
   git init
   git add .
   git commit -m "Initial commit: AuraLiveTV"
   git branch -M main
   git remote add origin https://github.com/你的用户名/AuraLiveTV.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库顶部的 **Actions** 页面，等待 **Build tvOS IPA** 工作流运行完成（约 2–4 分钟）。
4. 点进构建记录，在底部 **Artifacts** 中下载 **`AuraLiveTV-tvOS-IPA`**，解压即可获得 **`AuraLiveTV-tvOS.ipa`**（真机 `arm64` 架构）。

### 第二步：把 `.ipa` 安装到你自己的 Apple TV

#### 方式 A：使用免费 Apple ID（Windows 原生，零费用）
1. 在 Windows 上安装 **iTunes**（微软商店外官方 exe 版）和 **Sideloadly**（[sideloadly.io](https://sideloadly.io/)）。
2. 将 Windows 电脑和 Apple TV 连在**同一个局域网 Wi-Fi** 下。
3. 在 Apple TV 上打开：**设置 → 遥控器与设备 → 远程 App 与设备**，与 Windows 电脑/Sideloadly 完成无线配对（若是 Apple TV HD 也可直接插 USB-C 线）。
4. 打开 Sideloadly：
   - 将下载的 `AuraLiveTV-tvOS.ipa` 拖入窗口；
   - 在 `iDevice` 下拉框中选择你的 Apple TV；
   - 输入你的 Apple ID，点击 **Start** 即可自动签名并安装到 Apple TV 桌面！
   > 说明：免费 Apple ID 签名有效期为 7 天，Sideloadly 开启 Wi-Fi 自动续签后会自动在后台续期，无需手动重装。

#### 方式 B：使用第三方 Apple TV 签名证书（一年不掉签，推荐长期使用）
如果你购买了支持 Apple TV 的开发者自签证书（`.p12` + `.mobileprovision`）：
- 可以直接使用 Sideloadly（在 Advanced Options 选择自定义证书）或签名工具签名后安装；
- 如果证书支持 iCloud Capability，可以把 `AuraLiveTV/Resources/AuraLiveTV.entitlements.example` 复制为 `AuraLiveTV.entitlements` 并在 `project.yml` 中启用，即可享受跨设备 iCloud 收藏夹同步。

---

## 目录结构

```text
AuraLiveTV/
├── .github/workflows/build-tvos-ipa.yml   # GitHub Actions 云端打包真机 .ipa
├── project.yml                            # XcodeGen 工程配置 (tvOS 16.0+)
└── AuraLiveTV/
    ├── App/AuraLiveTVApp.swift            # 入口与顶栏 TabView
    ├── Models/LiveModels.swift            # 房间、分区、画质/线路、弹幕模型
    ├── Stores/
    │   ├── AppSettingsStore.swift         # 弹幕、画质偏好与 Cookie 设置
    │   └── LibraryStore.swift             # 收藏夹、观看历史与 iCloud 同步
    ├── Services/
    │   ├── Core/                          # HTTP 客户端、平台协议与聚合调度
    │   ├── Platforms/                     # B站 / 虎牙 / 斗鱼 / 抖音解析器
    │   └── Danmaku/DanmakuClient.swift    # 原生 WebSocket 实时弹幕客户端
    ├── Views/
    │   ├── Components/LiveRoomCard.swift  # Apple TV 焦点视差卡片
    │   ├── Home/HomeView.swift            # 首页多平台聚合推荐 + 房间号直达
    │   ├── Browse/PlatformBrowseView.swift# 四大平台多级分区浏览
    │   ├── Search/SearchView.swift        # 全平台并发搜索
    │   ├── Library/LibraryView.swift      # 收藏夹开播追踪与观看历史
    │   ├── Settings/SettingsView.swift    # 弹幕与账号设置
    │   └── Player/                        # AVPlayer 硬解播放器 + 弹幕层 + 画质/线路切换浮层
    └── Resources/                         # Info.plist 与 tvOS 视差 App Icon 资源
```
