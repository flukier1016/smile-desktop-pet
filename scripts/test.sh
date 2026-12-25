#!/bin/zsh
# Usage: scripts/test.sh [directory for rendered scenes]
# Never opens a window or writes to ~/Library.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BUILD_DIR="$PROJECT_DIR/.build"

mkdir -p "$BUILD_DIR"
case "$(uname -m)" in
  arm64) target="arm64-apple-macos13.0" ;;
  x86_64) target="x86_64-apple-macos13.0" ;;
  *) echo "Unsupported architecture" >&2; exit 1 ;;
esac

# One binary for every suite: a new suite costs no extra compile.
xcrun --sdk macosx swiftc \
  -swift-version 5 -parse-as-library -D PET_TESTING -target "$target" \
  "$PROJECT_DIR"/Sources/*.swift \
  "$PROJECT_DIR"/Tests/*.swift \
  "$PROJECT_DIR/Tools/apply_codex_skin.swift" \
  -framework AppKit -framework QuartzCore -framework ScreenCaptureKit -framework Vision \
  -o "$BUILD_DIR/PetTests"
"$BUILD_DIR/PetTests" "$PROJECT_DIR/Assets/pet.png" ${1:+"$1"}
"$PROJECT_DIR/scripts/test-codex-skin.sh"
"$PROJECT_DIR/scripts/test-security-check.sh"
