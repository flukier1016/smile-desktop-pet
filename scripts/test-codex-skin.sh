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

# The scripts compile their tool every time. Once is enough here.
mkdir "$sandbox/tmp" "$sandbox/bin"
print -r -- '#!/bin/zsh
set -e
tool="${0:A:h}/tool"
[[ -x "$tool" ]] || /usr/bin/xcrun "${@[1,-2]}" "$tool"
cp "$tool" "${@[-1]}"' > "$sandbox/bin/xcrun"
chmod 700 "$sandbox/bin/xcrun"

skin() {
  HOME="$sandbox/home" CODEX_APP="$sandbox/ChatGPT.app" TMPDIR="$sandbox/tmp" PATH="$sandbox/bin:$PATH" \
    "$PROJECT_DIR/scripts/$1-codex-skin.sh" >"$sandbox/log" 2>&1
}
fail() { echo "Codex skin: $1" >&2; cat "$sandbox/log" >&2; exit 1 }
current_backup() { cat "$backups/smile-skin-latest-backup" }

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
backup=$(current_backup)
cmp -s "$fixture" "$backup" || fail "The backup must equal the old config"
[[ "$(stat -f %Lp "$backup")" == "600" ]] || fail "The backup must be private"

cp "$config" "$sandbox/first.toml"
skin install || fail "The second installation failed"
cmp -s "$sandbox/first.toml" "$config" || fail "A second installation must change nothing"
[[ "$(current_backup)" == "$backup" ]] || fail "An installed skin must not become the backup"

# Settings from after the installation must survive the removal, and so must a backup
# taken by another installation in between.
print -r -- $'\n[mcp_servers.later]\ntoken = "keep"' >> "$config"
cp "$fixture" "$sandbox/expected.toml"
print -r -- $'\n[mcp_servers.later]\ntoken = "keep"' >> "$sandbox/expected.toml"
skin install || fail "The third installation failed"
cmp -s "$sandbox/expected.toml" "$(current_backup)" || fail "The backup must have the new settings but not the skin"
skin uninstall || fail "The removal failed"
cmp -s "$sandbox/expected.toml" "$config" || fail "The removal must take back the skin and nothing else"
[[ -L "$config" && ! -e "$codex/pets/xiaoxiao" ]] || fail "The removal must delete the pet and keep the link"
skin uninstall && fail "A second removal has nothing to do"
cmp -s "$sandbox/expected.toml" "$config" || fail "A second removal must change nothing"

# CodexSkin/README.md: the backups may be deleted, also while the skin is installed.
skin install || fail "The installation after a removal failed"
rm "${backups:?}"/*
skin install || fail "The installation without a backup failed"
grep -q "xiaoxiao\|E15A4F" "$(current_backup)" && fail "The skin must not end up in its own backup"
rm "${backups:?}"/*
skin uninstall || fail "The removal without a backup failed"
grep -q "xiaoxiao\|E15A4F\|C4473D" "$config" && fail "Without a backup, the skin is still there"
grep -q '^untouched = "still-here"$' "$config" || fail "Without a backup, another setting is gone"
grep -q '^token = "keep"$' "$config" || fail "Without a backup, a new setting is gone"
[[ ! -e "$codex/pets/xiaoxiao" ]] || fail "Without a backup, the pet is still there"

# The home folder has another name now. The backup is still in it.
cp "$fixture" "$config"
skin install || fail "The installation before the move failed"
print -r -- "/Users/before/.codex/theme-backups/${$(current_backup):t}" > "$backups/smile-skin-latest-backup"
skin uninstall || fail "The removal after a move failed"
cmp -s "$fixture" "$config" || fail "After a move, the old values must still be found"

# The folder for pets is a link, and what it leads to is gone.
mv "$codex/pets" "$sandbox/pets"
ln -s "$sandbox/nowhere" "$codex/pets"
skin install && fail "Without the folder for pets, the installation must fail"
[[ -L "$codex/pets" ]] || fail "A failed installation must keep the link"
rm "${codex:?}/pets"
mv "$sandbox/pets" "$codex/pets"

# A folder that cannot be written to: the message says that nothing was changed.
cp "$config" "$sandbox/before.toml"
ls -AR "$codex" > "$sandbox/before.txt"
for folder in "$sandbox/dotfiles" "$codex"; do
  chmod 500 "$folder"
  skin install && fail "The installation needs to write to $folder"
  chmod 700 "$folder"
  grep -q "Nothing was changed" "$sandbox/log" || fail "A failed installation must say what it did"
  cmp -s "$sandbox/before.toml" "$config" || fail "A failed installation must not change the config"
  ls -AR "$codex" | cmp -s "$sandbox/before.txt" - || fail "A failed installation must leave nothing behind"
done

# Ctrl-C at the worst moment: the backup and the pet are there, the config is not yet
# changed. A stand-in for `install` stops the script while it copies the pet.
print -r -- '#!/bin/zsh
/usr/bin/install "$@"
[[ "$*" == *pet.json* ]] && kill -INT $PPID
exit 0' > "$sandbox/bin/install"
chmod 700 "$sandbox/bin/install"
skin install && fail "A stopped installation must not report success"
cmp -s "$sandbox/before.toml" "$config" || fail "A stopped installation must not change the config"
ls -AR "$codex" | cmp -s "$sandbox/before.txt" - || fail "A stopped installation must take back its files"
[[ -z "$(ls -A "$sandbox/tmp")" ]] || fail "Copies of the config must not stay in the temporary folder"
rm "${sandbox:?}/bin/install"

# The same while another backup is the current one: it has to stay the current one.
skin install || fail "The last installation failed"
print -r -- $'\n[mcp_servers.last]\ntoken = "keep"' >> "$config"
cp "$config" "$sandbox/before.toml"
cp "$backups/smile-skin-latest-backup" "$sandbox/pointer"
ls -AR "$codex" > "$sandbox/before.txt"
chmod 500 "$codex/pets/xiaoxiao"
skin install && fail "The pet cannot be written, so the installation must fail"
chmod 700 "$codex/pets/xiaoxiao"
cmp -s "$sandbox/before.toml" "$config" || fail "A failed update must not change the config"
cmp -s "$sandbox/pointer" "$backups/smile-skin-latest-backup" || fail "A failed update must keep the current backup"
ls -AR "$codex" | cmp -s "$sandbox/before.txt" - || fail "A failed update must take back its files"

echo "Codex skin scripts: install, reinstall, and remove without touching other settings."
