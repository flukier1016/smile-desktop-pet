#!/bin/zsh
# Takes back what the skin wrote. Everything changed since the installation stays.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
CODEX_CONFIG="$HOME/.codex/config.toml"
PET_DIR="$HOME/.codex/pets/xiaoxiao"
BACKUP_DIR="$HOME/.codex/theme-backups"
BACKUP_POINTER="$BACKUP_DIR/smile-skin-latest-backup"

if [[ ! -f "$BACKUP_POINTER" ]]; then
  echo "The skin is not installed, or it was removed already. Nothing was changed." >&2
  exit 1
fi
backup_path=$(<"$BACKUP_POINTER")
case "$backup_path" in
  "$BACKUP_DIR"/config-before-smile-skin-*.toml) ;;
  *)
    echo "Refusing unexpected backup path: $backup_path" >&2
    exit 1
    ;;
esac
if [[ ! -f "$backup_path" ]]; then
  echo "Backup not found: $backup_path" >&2
  exit 1
fi

if [[ -f "$CODEX_CONFIG" ]]; then
  umask 077
  work_dir=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-codex-skin.XXXXXX")
  trap 'rm -r "${work_dir:?}"' EXIT
  skin_tool="$work_dir/apply_codex_skin"
  xcrun --sdk macosx swiftc -parse-as-library "$PROJECT_DIR/Tools/apply_codex_skin.swift" -o "$skin_tool"
  if ! "$skin_tool" --restore "$backup_path" "$CODEX_CONFIG"; then
    echo "The config from before the installation is at $backup_path" >&2
    exit 1
  fi
fi

for file in pet.json spritesheet.png; do
  if [[ -f "$PET_DIR/$file" ]]; then
    rm "${PET_DIR:?}/${file:?}"
  fi
done
rmdir "$PET_DIR" 2>/dev/null || true
rm "${BACKUP_POINTER:?}"

echo "The config from before the installation stays at $backup_path"
echo "Restart Codex to finish restoring the previous appearance."
