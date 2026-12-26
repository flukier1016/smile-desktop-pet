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

# Everything is checked before the first change.
for folder in "${CODEX_CONFIG:A:h}" "$HOME/.codex"; do
  if [[ ! -w "$folder" ]]; then
    echo "Cannot write to $folder. Nothing was changed." >&2
    exit 1
  fi
done

umask 077
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-codex-skin.XXXXXX")
before="$work_dir/before.toml"
created=()
old_pointer=""
finished=0
# As long as the config itself has not changed, an error or Ctrl-C takes back everything.
clean_up() {
  if (( ! finished )) && cmp -s "$before" "$CODEX_CONFIG"; then
    for item in "${(Oa)created[@]}"; do
      if [[ -d "$item" ]]; then rmdir "${item:?}" 2>/dev/null || true; else rm -f "${item:?}"; fi
    done
    [[ -z "$old_pointer" ]] || print -r -- "$old_pointer" > "$BACKUP_POINTER"
    echo "Nothing was changed." >&2
  fi
  rm -r "${work_dir:?}"
}
trap clean_up EXIT
# Without these, zsh would skip the trap above.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
cp "$CODEX_CONFIG" "$before"
skin_tool="$work_dir/apply_codex_skin"
xcrun --sdk macosx swiftc -parse-as-library "$PROJECT_DIR/Tools/apply_codex_skin.swift" -o "$skin_tool"

# Empty if there is no usable backup. The tool then recognizes an installed skin itself.
# Only the name counts, because the home folder may have been called something else.
previous_backup=()
if [[ -f "$BACKUP_POINTER" ]]; then
  old_pointer=$(<"$BACKUP_POINTER")
  if [[ "${old_pointer:t}" == config-before-smile-skin-*.toml && -f "$BACKUP_DIR/${old_pointer:t}" ]]; then
    previous_backup=("$BACKUP_DIR/${old_pointer:t}")
  fi
fi

# The config without the skin. If the skin is installed already, its own values must
# not end up in the backup, because they could never be removed again.
without_skin="$work_dir/without-skin.toml"
cp "$before" "$without_skin"
"$skin_tool" remove "$without_skin" "${previous_backup[@]}"
# A config that cannot be edited safely ends the installation here.
trial="$work_dir/trial.toml"
cp "$before" "$trial"
"$skin_tool" install "$trial" "${previous_backup[@]}"

# Notes down what is new before it is there. A link that leads nowhere is not new.
is_new() { [[ -e "$1" || -L "$1" ]] || created+=("$1"); }
for folder in "$BACKUP_DIR" "${PET_DIR:h}" "$PET_DIR"; do
  is_new "$folder"
  mkdir -p "$folder"
done
if (( ${#previous_backup} )) && cmp -s "${previous_backup[1]}" "$without_skin"; then
  backup_path="${previous_backup[1]}"
else
  backup_path="$BACKUP_DIR/config-before-smile-skin-$(date -u +%Y%m%dT%H%M%SZ)-$$.toml"
  is_new "$backup_path"
  cp "$without_skin" "$backup_path"
  is_new "$BACKUP_POINTER"
  print -r -- "$backup_path" > "$BACKUP_POINTER"
fi
for file in spritesheet.png pet.json; do
  is_new "$PET_DIR/$file"
  install -m 0644 "$PROJECT_DIR/CodexSkin/$file" "$PET_DIR/$file"
done
"$skin_tool" install "$CODEX_CONFIG" "${previous_backup[@]}"
chmod 600 "$CODEX_CONFIG"
finished=1

echo "Installed Codex skin: 肉鱼"
echo "Backup: $backup_path"
echo "Restart Codex if the pet does not refresh immediately."
