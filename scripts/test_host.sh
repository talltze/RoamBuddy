#!/usr/bin/env bash
# Compile and run the Foundation-level file & APN profile engine tests with the macOS SDK.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
OUT="$ROOT/.build/host-tests"
mkdir -p "$OUT"

SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun --sdk macosx clang \
    -fobjc-arc -fmodules -fmodules-cache-path="$OUT/module-cache" \
    -isysroot "$SDK" -Wall -Wextra -Werror \
    -Wno-deprecated-declarations \
    -I"$ROOT/Sources/ObjC" -I"$ROOT/Sources/ObjC/Vendor/WQAccess" \
    "$ROOT/Sources/ObjC/CarrierEngine.m" \
    "$ROOT/Tests/CarrierEngineTests.m" \
    "$ROOT/Sources/ObjC/Vendor/WQAccess/WQAccess.m" \
    "$ROOT/Sources/ObjC/Vendor/WQAccess/WQHotdog.m" \
    "$ROOT/Sources/ObjC/Vendor/WQAccess/WQLocalization.m" \
    "$ROOT/Sources/ObjC/Vendor/WQAccess/WQCore.m" \
    "$ROOT/Sources/ObjC/Vendor/WQAccess/WQLaunchServices.m" \
    -framework Foundation -lsqlite3 \
    -o "$OUT/CarrierEngineTests"

"$OUT/CarrierEngineTests"

xcrun --sdk macosx swiftc \
    -sdk "$SDK" -parse-as-library \
    -module-cache-path "$OUT/module-cache" \
    "$ROOT/Sources/Swift/APNProfileBuilder.swift" \
    "$ROOT/Tests/APNProfileTests.swift" \
    -o "$OUT/APNProfileTests"

"$OUT/APNProfileTests"
