#!/bin/zsh
# Installs and removes the Codex skin for real, but in a temporary home folder and with
# a stand-in for the Codex app. Never touches ~/.codex.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-skin-test.XXXXXX")
trap 'rm -r "${sandbox:?}"' EXIT
fixture="$PROJECT_DIR/Tests/CodexSkinConfigFixture.toml"
codex="$sandbox/home/.codex"
config="$codex/config.toml"
backups="$codex/theme-backups"
mkdir -p "$codex" "$sandbox/ChatGPT.app/Contents"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.openai.codex" \
  "$sandbox/ChatGPT.app/Contents/Info.plist" >/dev/null

skin() { HOME="$sandbox/home" CODEX_APP="$sandbox/ChatGPT.app" "$PROJECT_DIR/scripts/$1-codex-skin.sh" >"$sandbox/log" 2>&1 }
fail() { echo "Codex skin: $1" >&2; cat "$sandbox/log" >&2; exit 1 }

# A config that cannot be edited safely: nothing at all may change.
print -r -- 'desktop = { appearanceTheme = "light" }' > "$config"
cp "$config" "$sandbox/unclear.toml"
skin install && fail "An unclear config must stop the installation"
cmp -s "$sandbox/unclear.toml" "$config" || fail "A stopped installation must not change the config"
[[ "$(ls -A "$codex")" == "config.toml" ]] || fail "A stopped installation must leave nothing behind"
skin uninstall && fail "There is nothing to remove after a stopped installation"

# The config is a link, as in many dotfiles repositories.
mkdir "$sandbox/dotfiles"
cp "$fixture" "$sandbox/dotfiles/codex.toml"
ln -sf "$sandbox/dotfiles/codex.toml" "$config"
skin install || fail "The installation failed"
[[ -L "$config" ]] || fail "The config must stay a link"
[[ "$(stat -L -f %Lp "$config")" == "600" ]] || fail "The config must be private"
grep -q '^model = "keep-me"$' "$config" || fail "The model is gone"
grep -q '^untouched = "still-here"$' "$config" || fail "Another setting in [desktop] is gone"
grep -q '^key = "value"$' "$config" || fail "Another table is gone"
[[ "$(grep -c '^selected-avatar-id = "custom:xiaoxiao"$' "$config")" == "1" ]] || fail "The pet is not selected"
[[ "$(grep -c '^\[desktop\.appearanceDarkChromeTheme\]$' "$config")" == "1" ]] || fail "The dark colors are missing"
[[ -f "$codex/pets/xiaoxiao/spritesheet.png" && -f "$codex/pets/xiaoxiao/pet.json" ]] || fail "The pet is missing"
backup=$(<"$backups/smile-skin-latest-backup")
cmp -s "$fixture" "$backup" || fail "The backup must equal the old config"
[[ "$(stat -f %Lp "$backup")" == "600" ]] || fail "The backup must be private"

cp "$config" "$sandbox/first.toml"
skin install || fail "The second installation failed"
cmp -s "$sandbox/first.toml" "$config" || fail "A second installation must change nothing"
[[ "$(<"$backups/smile-skin-latest-backup")" == "$backup" ]] || fail "An installed skin must not become the backup"

# Settings from after the installation must survive the removal, and so must a backup
# taken by another installation in between.
print -r -- $'\n[mcp_servers.later]\ntoken = "keep"' >> "$config"
cp "$fixture" "$sandbox/expected.toml"
print -r -- $'\n[mcp_servers.later]\ntoken = "keep"' >> "$sandbox/expected.toml"
skin install || fail "The third installation failed"
cmp -s "$sandbox/expected.toml" "$(<"$backups/smile-skin-latest-backup")" || fail "The backup must have the new settings but not the skin"
skin uninstall || fail "The removal failed"
cmp -s "$sandbox/expected.toml" "$config" || fail "The removal must take back the skin and nothing else"
[[ -L "$config" && ! -e "$codex/pets/xiaoxiao" ]] || fail "The removal must delete the pet and keep the link"
skin uninstall && fail "A second removal has nothing to do"
cmp -s "$sandbox/expected.toml" "$config" || fail "A second removal must change nothing"

echo "Codex skin scripts: install, reinstall, and remove without touching other settings."
