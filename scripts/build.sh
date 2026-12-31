#!/bin/zsh
# 构建 RoamBuddy（漫游助手 · Liquid Glass Edition）未签名 / ad-hoc IPA（与 GlassKing 构建范式一致）
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
TARGET="arm64-apple-ios26.0"
MINVER="-miphoneos-version-min=26.0"
APPNAME="RoamBuddy"
BUILD="$ROOT/build"
CACHE_ROOT="${CS_CACHE_ROOT:-$BUILD/cache}"
CACHE_OBJC="$CACHE_ROOT/objc"
MODCACHE="${CS_MODCACHE:-$CACHE_ROOT/module-cache}"
JOBS="${CS_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
OUT="${CS_OUT:-$ROOT/artifacts/${APPNAME}_${VERSION}.ipa}"

rm -rf "$BUILD/obj" "$BUILD/swiftobj"
mkdir -p "$BUILD/obj" "$BUILD/swiftobj" "$BUILD/Payload/$APPNAME.app" "$MODCACHE" "$(dirname "$OUT")"

echo "== 1/5 编译 Objective-C 与 WQAccess (-P $JOBS, cache=${CS_USE_OBJ_CACHE:-0}) =="
OBJC_SRCS=(Sources/ObjC/*.m(N) Sources/ObjC/Vendor/WQAccess/*.m(N))
if [ "${CS_USE_OBJ_CACHE:-0}" = "1" ] && [ -f "$CACHE_OBJC/.complete" ]; then
  echo "  [cache hit] Objective-C objects (${#OBJC_SRCS[@]} files)"
  cp "$CACHE_OBJC"/*.o "$BUILD/obj/"
elif [ ${#OBJC_SRCS[@]} -gt 0 ]; then
  echo "  [compile] ${#OBJC_SRCS[@]} Objective-C files (-P $JOBS)"
  export CS_SDK="$SDK" CS_MINVER="$MINVER" CS_ROOT="$ROOT" CS_BUILD="$BUILD" CS_MODCACHE="$MODCACHE"
  printf '%s\0' "${OBJC_SRCS[@]}" | xargs -0 -P "$JOBS" -n 1 zsh -euo pipefail -c '
    f="$1"
    b="$(basename "$f" .m)"
    xcrun --sdk iphoneos clang -arch arm64 "$CS_MINVER" -isysroot "$CS_SDK" \
      -fobjc-arc -fmodules "-fmodules-cache-path=$CS_MODCACHE" -O2 \
      -I "$CS_ROOT/Sources/ObjC" -I "$CS_ROOT/Sources/ObjC/Vendor/WQAccess" \
      -Wno-deprecated-declarations -Wno-arc-performSelector-leaks -Wno-format \
      -c "$f" -o "$CS_BUILD/obj/$b.o"
  ' _
  if [ "${CS_USE_OBJ_CACHE:-0}" = "1" ]; then
    rm -rf "$CACHE_OBJC"
    mkdir -p "$CACHE_OBJC"
    for f in "${OBJC_SRCS[@]}"; do
      b="$(basename "$f" .m)"
      cp "$BUILD/obj/$b.o" "$CACHE_OBJC/$b.o"
    done
    touch "$CACHE_OBJC/.complete"
  fi
fi

echo "== 2/5 编译 SwiftUI (-j $JOBS) =="
(cd "$BUILD/swiftobj" && xcrun swiftc -j "$JOBS" -sdk "$SDK" -target "$TARGET" -parse-as-library -O \
  -module-cache-path "$MODCACHE" \
  -I "$ROOT/Sources/ObjC" -I "$ROOT/Sources/ObjC/Vendor/WQAccess" \
  -import-objc-header "$ROOT/Sources/CarrierSwitch-Bridging-Header.h" \
  -module-name "$APPNAME" -Xfrontend -disable-sandbox -c "$ROOT"/Sources/Swift/*.swift)

echo "== 3/5 链接 =="
APP="$BUILD/Payload/$APPNAME.app"
rm -rf "$APP"
mkdir -p "$APP"
xcrun --sdk iphoneos clang -arch arm64 "$MINVER" -isysroot "$SDK" -o "$APP/$APPNAME" \
  "$BUILD"/obj/*.o "$BUILD"/swiftobj/*.o \
  -L "$SDK/usr/lib/swift" -Wl,-rpath,/usr/lib/swift \
  -framework UIKit -framework SwiftUI -framework Foundation -framework Security \
  -framework FileProvider -framework CoreGraphics -framework Combine \
  -framework CoreTelephony -framework UniformTypeIdentifiers \
  -lsqlite3 -lobjc -Wl,-ObjC

echo "== 4/5 组装应用包与图标 =="
cp Resources/Info.plist "$APP/Info.plist"
cp Resources/OpenSourceNotice.txt "$APP/OpenSourceNotice.txt"
cp LICENSE "$APP/LICENSE"
cp Resources/AppLogo.png "$APP/AppLogo.png"
cp Resources/GitHubMark.png "$APP/GitHubMark.png"
cp Resources/CarrierLogoCMCC.png "$APP/CarrierLogoCMCC.png"
cp Resources/CarrierLogoUnicom.png "$APP/CarrierLogoUnicom.png"
cp Resources/CarrierLogoTelecom.png "$APP/CarrierLogoTelecom.png"
cp Resources/CarrierLogoCBN.png "$APP/CarrierLogoCBN.png"
cp Resources/CarrierLogoCTM.png "$APP/CarrierLogoCTM.png"
cp -R Resources/zh-Hans.lproj "$APP/zh-Hans.lproj"
cp -R Resources/en.lproj "$APP/en.lproj"

xcrun actool "$ROOT/Resources/Assets.xcassets" --compile "$APP" --platform iphoneos \
  --target-device iphone --minimum-deployment-target 26.0 --app-icon AppIcon \
  --output-partial-info-plist "$BUILD/IconInfo.plist"
test -s "$APP/Assets.car"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons" "$APP/Info.plist" || true
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons~ipad" "$APP/Info.plist" || true
/usr/libexec/PlistBuddy -c "Merge '$BUILD/IconInfo.plist'" "$APP/Info.plist"

cp Resources/Assets.xcassets/AppIcon.appiconset/icon-180.png "$APP/AppIcon60x60@3x.png"
cp Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png "$APP/AppIcon1024.png"
printf 'APPL????' > "$APP/PkgInfo"

echo "== 5/5 签名与打包 =="
ENTITLEMENTS="${CS_ENTITLEMENTS:-Resources/CarrierSwitch.entitlements}"
if [ ! -f "$ENTITLEMENTS" ]; then echo "entitlements not found: $ENTITLEMENTS" >&2; exit 1; fi
codesign -f -s - --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP"
codesign -dv --entitlements - "$APP" 2>&1 | head -20 || true
rm -f "$OUT"
(cd "$BUILD" && zip -qry "$OUT" "Payload")
echo "IPA: $OUT"
ls -lh "$OUT"
