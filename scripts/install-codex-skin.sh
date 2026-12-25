#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
CODEX_APP="${CODEX_APP:-/Applications/ChatGPT.app}"
CODEX_CONFIG="$HOME/.codex/config.toml"
PET_DIR="$HOME/.codex/pets/xiaoxiao"
BACKUP_DIR="$HOME/.codex/theme-backups"
BACKUP_POINTER="$BACKUP_DIR/smile-skin-latest-backup"
SPRITESHEET="$PROJECT_DIR/CodexSkin/spritesheet.png"

if [[ ! -d "$CODEX_APP" ]]; then
  echo "Official Codex app not found at $CODEX_APP" >&2
  exit 1
fi
bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$CODEX_APP/Contents/Info.plist")
if [[ "$bundle_id" != "com.openai.codex" ]]; then
  echo "Unexpected bundle identifier: $bundle_id" >&2
  exit 1
fi
if [[ ! -f "$CODEX_CONFIG" ]]; then
  echo "Codex config not found at $CODEX_CONFIG" >&2
  exit 1
fi
if [[ ! -f "$SPRITESHEET" ]]; then
  echo "Missing Codex pet spritesheet" >&2
  exit 1
fi

width=$(sips -g pixelWidth "$SPRITESHEET" | awk '/pixelWidth/ {print $2}')
height=$(sips -g pixelHeight "$SPRITESHEET" | awk '/pixelHeight/ {print $2}')
alpha=$(sips -g hasAlpha "$SPRITESHEET" | awk '/hasAlpha/ {print $2}')
if [[ "$width" != "1536" || "$height" != "2288" || "$alpha" != "yes" ]]; then
  echo "Invalid spritesheet: expected 1536x2288 RGBA" >&2
  exit 1
fi

umask 077
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-codex-skin.XXXXXX")
trap 'rm -r "${work_dir:?}"' EXIT
skin_tool="$work_dir/apply_codex_skin"
xcrun --sdk macosx swiftc -parse-as-library "$PROJECT_DIR/Tools/apply_codex_skin.swift" -o "$skin_tool"

# The config without the skin. If the skin is installed already, its own values must
# not end up in the backup, because they could never be removed again.
without_skin="$work_dir/without-skin.toml"
cp "$CODEX_CONFIG" "$without_skin"
previous_backup=""
if [[ -f "$BACKUP_POINTER" ]]; then
  previous_backup=$(<"$BACKUP_POINTER")
  case "$previous_backup" in
    "$BACKUP_DIR"/config-before-smile-skin-*.toml)
      [[ -f "$previous_backup" ]] || previous_backup=""
      ;;
    *) previous_backup="" ;;
  esac
fi
if [[ -n "$previous_backup" ]]; then
  "$skin_tool" --restore "$previous_backup" "$without_skin" >/dev/null
fi

# A config that cannot be edited safely ends the installation here, before anything
# has changed.
trial="$work_dir/trial.toml"
cp "$CODEX_CONFIG" "$trial"
"$skin_tool" "$trial" >/dev/null

if [[ -n "$previous_backup" ]] && cmp -s "$previous_backup" "$without_skin"; then
  backup_path="$previous_backup"
else
  mkdir -p "$BACKUP_DIR"
  backup_path="$BACKUP_DIR/config-before-smile-skin-$(date -u +%Y%m%dT%H%M%SZ)-$$.toml"
  cp "$without_skin" "$backup_path"
  print -r -- "$backup_path" > "$BACKUP_POINTER"
fi

mkdir -p "$PET_DIR"
install -m 0644 "$SPRITESHEET" "$PET_DIR/spritesheet.png"
install -m 0644 "$PROJECT_DIR/CodexSkin/pet.json" "$PET_DIR/pet.json"
"$skin_tool" "$CODEX_CONFIG"
chmod 600 "$CODEX_CONFIG"

echo "Installed Codex skin: 肉鱼"
echo "Backup: $backup_path"
echo "Restart Codex if the pet does not refresh immediately."
