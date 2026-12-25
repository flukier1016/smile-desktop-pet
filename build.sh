#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
BUILD_DIR="$PROJECT_DIR/.build"
APP_DIR="$PROJECT_DIR/肉鱼桌宠.app"
# Built from scratch, because files left over from an older build would be signed and
# packaged as well. And built elsewhere, so that a failed build keeps the old app.
NEW_APP="$BUILD_DIR/肉鱼桌宠.app"
CONTENTS_DIR="$NEW_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "${NEW_APP:?}"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$BUILD_DIR"

if [[ -f "$PROJECT_DIR/Assets/pet_chroma.png" ]]; then
  python3 "$PROJECT_DIR/Tools/remove_chroma.py" \
    "$PROJECT_DIR/Assets/pet_chroma.png" \
    "$PROJECT_DIR/Assets/pet.png"
fi

if [[ ! -f "$PROJECT_DIR/Assets/pet.png" ]]; then
  echo "Missing required sprite: Assets/pet.png" >&2
  exit 1
fi
if [[ ! -f "$PROJECT_DIR/Assets/AppIcon.icns" ]]; then
  echo "Missing required icon: Assets/AppIcon.icns" >&2
  exit 1
fi

build_arch() {
  xcrun --sdk macosx swiftc \
    -swift-version 5 \
    -parse-as-library \
    -O \
    -target "$1-apple-macos13.0" \
    "$PROJECT_DIR"/Sources/*.swift \
    -framework AppKit \
    -framework QuartzCore \
    -framework ScreenCaptureKit \
    -framework Vision \
    -o "$BUILD_DIR/SmilePet-$1"
}

# The two architectures do not depend on each other, so compile them together.
build_arch arm64 & arm_pid=$!
build_arch x86_64 & intel_pid=$!
failed=0
wait "$arm_pid" || failed=1
wait "$intel_pid" || failed=1
(( failed == 0 )) || { echo "Compilation failed" >&2; exit 1; }

lipo -create \
  "$BUILD_DIR/SmilePet-arm64" \
  "$BUILD_DIR/SmilePet-x86_64" \
  -output "$MACOS_DIR/SmilePet"

cp "$PROJECT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$PROJECT_DIR/Assets/pet.png" "$RESOURCES_DIR/pet.png"
cp "$PROJECT_DIR/Assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
chmod +x "$MACOS_DIR/SmilePet"
codesign --force --deep --sign - "$NEW_APP" >/dev/null
rm -rf "${APP_DIR:?}"
mv "$NEW_APP" "$APP_DIR"

echo "Built: $APP_DIR"
