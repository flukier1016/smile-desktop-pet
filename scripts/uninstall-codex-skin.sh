#!/bin/zsh
# Takes back what the skin wrote. Everything changed since the installation stays.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
CODEX_CONFIG="$HOME/.codex/config.toml"
PET_DIR="$HOME/.codex/pets/xiaoxiao"
BACKUP_DIR="$HOME/.codex/theme-backups"
BACKUP_POINTER="$BACKUP_DIR/smile-skin-latest-backup"

# Empty if the backup was deleted. The skin can be removed without it, but the values
# that it replaced are unknown then. Only the name counts, because the home folder may
# have been called something else.
backup=()
if [[ -f "$BACKUP_POINTER" ]]; then
  pointer=$(<"$BACKUP_POINTER")
  if [[ "${pointer:t}" == config-before-smile-skin-*.toml && -f "$BACKUP_DIR/${pointer:t}" ]]; then
    backup=("$BACKUP_DIR/${pointer:t}")
  fi
fi

changed=0
if [[ -f "$CODEX_CONFIG" ]]; then
  umask 077
  work_dir=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-codex-skin.XXXXXX")
  trap 'rm -r "${work_dir:?}"' EXIT
  # Without these, zsh would skip the trap above.
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  skin_tool="$work_dir/apply_codex_skin"
  xcrun --sdk macosx swiftc -parse-as-library "$PROJECT_DIR/Tools/apply_codex_skin.swift" -o "$skin_tool"
  cp "$CODEX_CONFIG" "$work_dir/before.toml"
  if ! "$skin_tool" remove "$CODEX_CONFIG" "${backup[@]}"; then
    (( ${#backup} )) && echo "The config from before the installation is at ${backup[1]}" >&2
    exit 1
  fi
  cmp -s "$work_dir/before.toml" "$CODEX_CONFIG" || changed=1
fi

for file in "$PET_DIR/pet.json" "$PET_DIR/spritesheet.png" "$BACKUP_POINTER"; do
  if [[ -f "$file" ]]; then
    rm "${file:?}"
    changed=1
  fi
done
rmdir "$PET_DIR" 2>/dev/null || true

if (( ! changed )); then
  echo "The skin is not installed, or it was removed already. Nothing was changed." >&2
  exit 1
fi
if (( ${#backup} )); then
  echo "Removed the Codex skin. The config from before the installation stays at ${backup[1]}"
else
  echo "Removed the Codex skin. Its backup is gone, so Codex uses its own appearance now."
fi
echo "Restart Codex to finish restoring the previous appearance."
