#!/bin/sh
# 在小账工程里编译真机包并打成未签名 ipa
# 说明：虚拟机内 CoreSimulator 运行时注册异常，actool 会拒绝编译资源目录，
#      因此构建期间临时移出 Assets.xcassets，构建完再把 App 图标
#      直接摆进 .app 并用 PlistBuddy 写 CFBundleIcons（等价于 actool 的产物）。
set -e
cd ~/XiaoZhang
OUT=~/XiaoZhang-unsigned.ipa
rm -rf build

MOVED=0
if [ -d XiaoZhang/Assets.xcassets ]; then
  mv XiaoZhang/Assets.xcassets /tmp/Assets.xcassets.hold
  MOVED=1
fi

xcodebuild -project XiaoZhang.xcodeproj -target XiaoZhang -sdk iphoneos \
  -configuration Release -arch arm64 CODE_SIGNING_ALLOWED=NO \
  build > /tmp/build_ipa.log 2>&1 || {
    STATUS=$?
    [ "$MOVED" = "1" ] && mv /tmp/Assets.xcassets.hold XiaoZhang/Assets.xcassets
    echo "BUILD FAILED ($STATUS)"
    grep -E "error:" /tmp/build_ipa.log | head -20
    exit 1
  }

[ "$MOVED" = "1" ] && mv /tmp/Assets.xcassets.hold XiaoZhang/Assets.xcassets

APP=build/Release-iphoneos/XiaoZhang.app

# ---- 图标 & 文稿目录共享 ----
PL="$APP/Info.plist"
P=/usr/libexec/PlistBuddy
if [ -d XiaoZhang/AppIcon ]; then
  cp -f XiaoZhang/AppIcon/*.png "$APP"/
fi
if [ -f "$APP/AppIcon60x60@2x.png" ]; then
  $P -c "Delete :CFBundleIcons" "$PL" >/dev/null 2>&1 || true
  $P -c "Add :CFBundleIcons dict" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon dict" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName string AppIcon" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles array" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:0 string AppIcon60x60" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:1 string AppIcon29x29" "$PL"
  $P -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:2 string AppIcon40x40" "$PL"
  echo "icon: $(ls "$APP"/AppIcon*.png | wc -l | tr -d ' ') png"
else
  echo "icon: 缺失（XiaoZhang/AppIcon）"
fi
# 「文件」App 里能看到 App 的文稿目录，备份文件才翻得到
$P -c "Add :UIFileSharingEnabled bool true" "$PL" >/dev/null 2>&1 || \
  $P -c "Set :UIFileSharingEnabled true" "$PL"
$P -c "Add :LSSupportsOpeningDocumentsInPlace bool true" "$PL" >/dev/null 2>&1 || \
  $P -c "Set :LSSupportsOpeningDocumentsInPlace true" "$PL"

rm -rf /tmp/Payload && mkdir -p /tmp/Payload
cp -R "$APP" /tmp/Payload/
rm -f "$OUT"
cd /tmp && zip -qry "$OUT" Payload

echo "BUILD OK"
echo "ipa: $OUT  ($(du -h "$OUT" | cut -f1))"
lipo -info "$HOME/XiaoZhang/$APP/XiaoZhang"
