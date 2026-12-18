#!/usr/bin/env bash
# 在 macOS + Flutter 3.35（Xcode 26 SDK）环境下运行，产出可自签 IPA。
# 用法：bash build_self_sign_ipa.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if ! command -v flutter >/dev/null 2>&1; then
  echo "请先安装 Flutter 3.35 并加入 PATH" >&2
  exit 1
fi

echo "Using: $(flutter --version | head -1)"

# 1. 备份手写的 iOS 自定义文件
rm -rf /tmp/taowork_ios_custom
mkdir -p /tmp/taowork_ios_custom
cp -R ios /tmp/taowork_ios_custom/

# 2. 用官方模板补齐 Runner.xcodeproj 等标准工程文件
flutter create --platforms=ios --org com.taowork --project-name taowork --no-pub bootstrap
rm -rf ios
cp -R bootstrap/ios ./ios
rm -rf bootstrap

# 3. 恢复自定义文件
cp -R /tmp/taowork_ios_custom/ios/Runner/AppDelegate.swift ios/Runner/
cp /tmp/taowork_ios_custom/ios/Runner/NativeBridge.swift ios/Runner/
cp /tmp/taowork_ios_custom/ios/Runner/GlassDock.swift ios/Runner/
cp /tmp/taowork_ios_custom/ios/Runner/GlassNavigationBar.swift ios/Runner/
cp /tmp/taowork_ios_custom/ios/Runner/Runner.entitlements ios/Runner/
cp /tmp/taowork_ios_custom/ios/Runner/PrivacyInfo.xcprivacy ios/Runner/
cp -R /tmp/taowork_ios_custom/ios/RunnerWidget ios/
cp -R /tmp/taowork_ios_custom/ios/Scripts ios/

PLIST=ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Tao work" "$PLIST"
# URL Scheme（Widget 拍照入口 + 企微返回）
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes array" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0 dict" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLName string com.taowork.taowork" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string taowork" "$PLIST" 2>/dev/null || true
# 允许查询微信/企微是否安装
/usr/libexec/PlistBuddy -c "Add :LSApplicationQueriesSchemes array" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :LSApplicationQueriesSchemes:0 string wxwork" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :LSApplicationQueriesSchemes:1 string weixin" "$PLIST" 2>/dev/null || true
# 权限描述
/usr/libexec/PlistBuddy -c "Add :NSCameraUsageDescription string 用于拍摄班次表和报数凭证，自动识别填入" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSPhotoLibraryUsageDescription string 用于选择照片识别并填入报数" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSPhotoLibraryAddUsageDescription string 用于保存识别后的照片到相册" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSSpeechRecognitionUsageDescription string 用于把您说出的报数内容识别并自动填入" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSMicrophoneUsageDescription string 用于语音输入报数" "$PLIST" 2>/dev/null || true

# 4. 注入 WidgetKit target
gem install xcodeproj --no-document || sudo gem install xcodeproj --no-document
ruby ios/Scripts/add_widget_target.rb

# 5. 构建并打包 ad-hoc 签名 IPA（无描述文件，可直接重签）
flutter pub get
flutter build ios --release --no-codesign

rm -rf Payload
mkdir -p Payload
cp -R build/ios/iphoneos/Runner.app Payload/
if [ -d Payload/Runner.app/PlugIns ]; then
  find Payload/Runner.app/PlugIns -maxdepth 1 -name '*.appex' -print0 \
    | xargs -0 -I {} codesign --force --sign - {}
fi
codesign --force --deep --sign - Payload/Runner.app
zip -qr taowork-self-sign-ready.ipa Payload

echo "IPA ready: $ROOT/taowork-self-sign-ready.ipa"
