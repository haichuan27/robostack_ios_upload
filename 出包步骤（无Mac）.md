# 没有 Mac，怎么拿到 iOS 的 ipa

Windows 编不出 iOS 包（苹果限制），所以用 **GitHub 免费提供的 macOS 机器**来编。
整个流程约 15 分钟，之后每次改代码重跑一遍就有新 ipa。

---

## 一、准备账号和仓库

1. 打开 <https://github.com> 注册账号（已有就登录）
2. 右上角 `+` → **New repository**
3. 填写：
   - Repository name：`robostack-ios`
   - 选择 **Private**（推荐，代码不公开）
   - **不要**勾选 "Add a README file" / .gitignore / license（保持空仓库）
4. 点 **Create repository**，复制页面上的仓库地址，形如：
   `https://github.com/你的账号/robostack-ios.git`

## 二、把工程推上去（二选一）

### 方式 A：命令行（推荐，最稳）

在 Windows 的 PowerShell 里执行（把地址换成你自己的）：

```powershell
powershell -ExecutionPolicy Bypass -File D:\AE\push_ios_to_github.ps1 -RepoUrl https://github.com/你的账号/robostack-ios.git
```

第一次会弹浏览器让你登录 GitHub，登录一次即可。
脚本会把 `D:\AE\robostack_ios` 提交并推送到 `main` 分支。

### 方式 B：网页拖拽上传（不想碰命令行时用）

1. 解压 `robostack_ios_upload.zip`（这个包的文件直接在根目录）
2. 在 GitHub 仓库页点 **Add file → Upload files**
3. 把解压出来的**所有内容**（包括 `.github`、`.gitignore` 这些以点开头的）一起拖进去
4. 底部点 **Commit changes**

> 注意：一定要把 `.github/workflows/ios.yml` 上传到**仓库根目录**的 `.github/workflows/` 下，
> 否则 Actions 不会运行。

## 三、等它自动编译

1. 进仓库 → 顶部 **Actions** 标签
2. 左侧选 **Build iOS (unsigned ipa)**
3. 看到一次运行（橙色小圆点表示进行中），点进去
4. 等待约 8~12 分钟，出现绿色 ✓
5. 拉到页面底部 **Artifacts** → 点 **robostack-mobile-ipa-unsigned** 下载
6. 解压得到 **`robostack-mobile-unsigned.ipa`**

> 免费额度：私有仓库每月 2000 分钟（macOS 按 10 倍计，约够 20 次构建）；
> 公开仓库的 macOS 构建完全免费，但代码会公开——因为这是机器人现场工具，建议用私有。

## 四、装到 iPhone（Windows 就能做）

1. Windows 安装 **iTunes**（或"Apple 设备"App）——Sideloadly 需要它的驱动
2. 安装 **Sideloadly**：<https://sideloadly.io/>
3. 数据线连 iPhone，手机上点「信任此电脑」
4. 打开 Sideloadly：
   - `IPA` 处选刚下载的 `robostack-mobile-unsigned.ipa`
   - `Apple ID` 填你的 Apple 账号
   - 点 Start，输入 Apple ID 密码
5. 手机「设置 → 通用 → VPN与设备管理」→ 信任你的开发者证书
6. **iOS 16 及以上还必须开「开发者模式」**：
   设置 → 隐私与安全性 → 开发者模式 → 打开 → 重启手机 → 确认

免费 Apple ID 签的应用 **7 天过期**，到期后用同一个 ipa 再跑一遍 Sideloadly 即可（不用重新编译）。

## 五、首次连机器人

1. 打开 App → 自动进「连接设置」→ 填机器人 IP（如 `192.168.10.106`）
2. 点「测试插件」「测试 ROS」
3. **系统会弹「允许查找并连接本地网络设备」→ 必须点允许**
   （误点拒绝：设置 → 隐私与安全性 → 本地网络 → 打开本 App；App 里也有一键跳转）
4. 进「地图」页点「从机器人选择地图」，能看到机器人上的地图列表就说明全通了

## 常见问题

| 现象 | 原因 / 解决 |
|---|---|
| Actions 里没有 workflow | `.github/workflows/ios.yml` 没上传到仓库根目录 |
| 构建失败提示 `sandbox is not in sync with the Podfile.lock` | `ios/` 里混进了 Podfile。本工程用 SPM，删掉 Podfile 即可 |
| 构建失败在 `flutter pub get` | 检查 `pubspec.lock` 是否被误传（本工程已 gitignore，不应上传） |
| App 装上但连不上机器人 | 99% 是本地网络权限没给，或 IP 填错 |
| 提示"不受信任的开发者" | 设置 → 通用 → VPN与设备管理 → 信任证书 |
| 打开 App 闪退 | iOS 16+ 没开「开发者模式」 |
