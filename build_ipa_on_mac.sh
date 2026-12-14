#!/usr/bin/env bash
# 在 macOS 上一键产出未签名 ipa
# 用法：bash build_ipa_on_mac.sh
#
# 产出：build/robostack-mobile-unsigned.ipa
# 之后拷到 Windows，用 Sideloadly + 免费 Apple ID 签名安装（7 天有效期）。

set -euo pipefail
cd "$(dirname "$0")"

echo "== 1/4 检查环境 =="
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "✗ 缺少 Xcode。请从 App Store 安装 Xcode，然后执行："
  echo "    sudo xcode-select --switch /Applications/Xcode.app"
  exit 1
fi
if ! command -v flutter >/dev/null 2>&1; then
  echo "✗ 缺少 Flutter。请安装 Flutter 并把 flutter 加到 PATH。"
  exit 1
fi
xcodebuild -version | head -1
flutter --version | head -1

echo
echo "== 2/4 拉依赖 =="
flutter pub get
# Flutter 3.50 默认用 Swift Package Manager 管理 iOS 依赖，不需要 CocoaPods。
# 注意：ios/ 目录里如果存在 Podfile，反而会导致
#   "The sandbox is not in sync with the Podfile.lock"
# 构建失败，所以本工程故意不提供 Podfile。
echo "iOS 依赖方式：Swift Package Manager（无需 pod install）"

echo
echo "== 3/4 编译（未签名）=="
flutter build ios --release --no-codesign

echo
echo "== 4/4 打包成 ipa =="
APP="build/ios/iphoneos/Runner.app"
if [ ! -d "$APP" ]; then
  echo "✗ 没找到 $APP，构建可能失败"
  exit 1
fi
rm -rf build/ipa
mkdir -p build/ipa/Payload
cp -R "$APP" build/ipa/Payload/
(cd build/ipa && zip -qry ../robostack-mobile-unsigned.ipa Payload)

echo
ls -lh build/robostack-mobile-unsigned.ipa
echo "✓ 完成：$(pwd)/build/robostack-mobile-unsigned.ipa"
echo
echo "下一步（Windows 上操作）："
echo "  1) 把这个 ipa 拷到 Windows"
echo "  2) 装 Sideloadly（https://sideloadly.io/），数据线连 iPhone"
echo "  3) 拖入 ipa，填 Apple ID，开始；手机上「设置→通用→VPN与设备管理」信任证书"
