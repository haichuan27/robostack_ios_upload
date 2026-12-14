# Robostack 手机版 —— iOS 工程

这是 **iOS 专用**的 Flutter 工程目录（不含 `android/`）。功能与 Android 版完全一致：

| 页签 | 功能 |
|---|---|
| 状态 | 插件服务链/采摘程序状态、机器人位姿、连接状态 |
| 建图 | 实时栅格地图（OccupancyGrid）+ 位姿箭头 + 开始/结束建图 + 保存地图 |
| 地图 | 从机器人直接选地图 → 改路网 → 一键存回机器人（含备份） |
| 任务 | 读取/修改机器人 `task.json` 点位，设为默认地图 |
| 插件 | 内嵌导航坐标插件网页（改坐标、备份恢复、启停程序） |

## iOS 移动端适配清单（v0.3.3）

代码层面为 iPhone 做的适配（Android 行为不受影响，全部用 `Platform.isIOS` 分支）：

| 适配点 | 不处理会怎样 | 处理方式 |
|---|---|---|
| **底部安全区** | `NavigationBar` 内部已含 `SafeArea`，页面里再包一层会在 iPhone 上多出约 34pt 空白 | 移除建图页/地图页内部多余的底部 `SafeArea` |
| **整页路由底部** | 连接设置、ROS 探测是 push 出来的全屏页，末尾内容被小黑条压住 | ListView 底部按 `MediaQuery.padding.bottom` 补 padding；探测页列表加 `SafeArea(top:false)` |
| **状态栏** | 深色背景 + 默认深色图标 → 状态栏看不见 | `SystemChrome.setSystemUIOverlayStyle` 统一浅色图标（iOS 用 `statusBarBrightness: dark`） |
| **动态字体** | 系统「文字大小」调到最大会把表格/按钮撑破 | `textScaler` 限制在 0.9~1.3 倍 |
| **左缘右滑返回** | iPhone 习惯右滑返回，没有会很难受 | Flutter 3.50 默认就是 Cupertino 转场（已核实 SDK，不需要手配） |
| **插件页网页返回** | WKWebView 默认不响应滑动返回，只能点刷新 | `setAllowsBackForwardNavigationGestures(true)` |
| **本地网络权限** | 用户点了「不允许」后连不上机器人，且没有任何提示 | 连接设置顶部提示卡 + 连不上时追加说明 + 「打开系统设置」直达 |
| **导出路径文案** | iOS 没有「手机文件夹」概念 | 改为「文件 App → 我的 iPhone → Robostack 手机版 → maps」 |
| **键盘遮挡** | 输入框被键盘挡住 | 连接设置整页可滚动 + 底部安全区 |

> 说明：`NSLocalNetworkUsageDescription` + `NSAppTransportSecurity` 在 `ios/Runner/Info.plist` 已配，
> 这是 iOS 能连上内网机器人的**前提**，删掉会直接连不上。

---

## ⚠️ 先说结论：iOS 只能在 macOS 上编译

Windows / Linux **无法**生成 iOS 包（Flutter 官方限制，`flutter build` 在 Windows 上没有 `ios` 子命令）。
本目录提供了两条出包路径：

| 路径 | 做法 |
|---|---|
| **有 Mac** | 复制本目录到 Mac，按下面「Mac 上编译」运行 |
| **没 Mac** | 把本目录推到 GitHub，Actions 自动跑 `.github/workflows/ios.yml`，在 Actions 页面下载 `robostack-mobile-unsigned.ipa` |

拿到 ipa 后，还需要**签名**才能装机 → 见「安装到 iPhone」。

---

## Mac 上编译

> 已备好一键脚本，有 Mac 的话只要两步：
>
> ```bash
> cd robostack_ios
> bash build_ipa_on_mac.sh      # 自动 pub get → 编译 → 打包 ipa
> ```
>
> 脚本会做环境检查（缺 Xcode / Flutter 会明确提示），产物：`build/robostack-mobile-unsigned.ipa`

手动步骤（脚本背后的命令）：

```bash
# 1. 环境：Xcode（App Store 装）+ 命令行工具
sudo xcode-select --switch /Applications/Xcode.app
xcodebuild -version

# 2. 依赖
flutter pub get

# 3. 编译（未签名）
flutter build ios --release --no-codesign

# 4. 打成 ipa
mkdir -p build/ipa/Payload
cp -R build/ios/iphoneos/Runner.app build/ipa/Payload/
cd build/ipa && zip -qry ../robostack-mobile-unsigned.ipa Payload
# 产物：build/robostack-mobile-unsigned.ipa
```

想在 Xcode 里直接跑到自己手机（会自动签名）：

```bash
open ios/Runner.xcworkspace
# Xcode → Runner target → Signing & Capabilities → Team 选自己的 Apple ID
# 然后 ⌘R 选真机运行
```

---

## 安装到 iPhone（三条路）

| 方式 | 需要什么 | 有效期 | 适合 |
|---|---|---|---|
| **A. PWA 免编译** | iPhone Safari 打开 `http://机器人IP:8632/` → 分享 → 添加到主屏幕 | 永久 | 改坐标/看状态/启停程序，**不需要 Mac 和 Apple ID**，今天就能用（无原生实时建图） |
| **B. Sideloadly 自签** | Windows 电脑 + 免费 Apple ID + 本目录出的 ipa | **7 天**，到期重签 | 自己一两台手机临时用 |
| **C. TestFlight** | 付费 Apple 开发者账号（￥688/年） | 90 天，可长期 | 现场多台 iPhone 正式用 |

> 没有 Mac 时最快出 ipa 的办法：在**本机 Windows** 执行
> `powershell -ExecutionPolicy Bypass -File D:\AE\push_ios_to_github.ps1 -RepoUrl https://github.com/你的账号/robostack-ios.git`
> 推到 GitHub 后 Actions 的 `macos-latest` 机器会自动编出 ipa（免费额度内），在运行记录里下载即可。

**方式 B**：Windows 装 [Sideloadly](https://sideloadly.io/) → 数据线连 iPhone → 拖入 ipa → 填 Apple ID →
开始；然后在 iPhone「设置 → 通用 → VPN与设备管理」信任开发者证书。

> **首次联网必须点「允许」**：iPhone 会弹「允许查找并连接本地网络设备」，
> 拒绝或忽略都会导致连不上机器人且不报错。可在「设置 → 隐私与安全性 → 本地网络」里改。

---

## 已配好的 iOS 关键项（别删）

| 配置 | 文件 | 作用 |
|---|---|---|
| `NSLocalNetworkUsageDescription` | `ios/Runner/Info.plist` | iOS 14+ 访问局域网设备的授权说明，**不配连不上机器人** |
| `NSAppTransportSecurity` | 同上 | 允许 http:// / ws:// 明文（内网机器人没有证书） |
| `UIFileSharingEnabled` | 同上 | 导出的地图能在「文件」App 里看到 |
| Swift Package Manager | `ios/Runner.xcodeproj` | Flutter 3.50 默认用 SPM 管理 iOS 依赖，**不要**再加 Podfile |
| 应用图标 15 个尺寸 | `ios/Runner/Assets.xcassets/` | 无透明通道（App Store 要求） |

Bundle ID：`com.robostack.robostackMobile`

---

## 和 Android 工程的关系

`lib/`、`assets/`、`test/`、`pubspec.yaml` 与 `D:\AE\robostack_mobile` **同源**。
改代码只在**主工程**（`D:\AE\robostack_mobile`）改，然后同步过来：

```powershell
powershell -ExecutionPolicy Bypass -File D:\AE\sync_to_ios.ps1
```

不要在这里单独改 `lib/`，否则两边会走偏（同步脚本会覆盖）。

---

## 目录结构

```
lib/                      Dart 源码（与 Android 工程相同）
ios/                      iOS 工程（Info.plist 已配好）
  Runner/Info.plist       局域网权限 / ATS 例外 / 文件共享
  Flutter/                SPM 依赖与构建配置（ephemeral 自动生成，勿提交）
  Runner/Assets.xcassets  应用图标与启动图
test/map_model_test.dart  路网解析单元测试
.github/workflows/ios.yml macOS 上自动出未签名 ipa
```
