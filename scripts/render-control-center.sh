#!/bin/zsh
# Usage: scripts/render-control-center.sh
# Redraws the control center picture in the README and on the website from the
# current code. No window is shown and no preference is read.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
mkdir -p "$PROJECT_DIR/.build"
work_dir=$(mktemp -d "$PROJECT_DIR/.build/render.XXXXXX")
trap 'rm -r "$work_dir"' EXIT

# Only the version, not the bundle identifier: that would open the real preferences.
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Info.plist")
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$work_dir/Info.plist" >/dev/null

xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -D PET_TESTING \
  -target "$(uname -m)-apple-macos13.0" \
  "$PROJECT_DIR"/Sources/*.swift "$PROJECT_DIR/Tools/render_control_center.swift" \
  -framework AppKit -framework QuartzCore -framework ScreenCaptureKit -framework Vision \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$work_dir/Info.plist" \
  -o "$work_dir/render"
"$work_dir/render" "$PROJECT_DIR/Assets/AppIcon.icns" "$work_dir/control-center.png"
for target in docs/media smilepet-landing/public; do
  cp "$work_dir/control-center.png" "$PROJECT_DIR/$target/control-center.png"
  echo "Updated $target/control-center.png"
done
