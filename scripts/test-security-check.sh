#!/bin/zsh
# Runs the security check on small repositories with one problem each.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/rouyu-check-test.XXXXXX")
trap 'chmod -R u+rw "${sandbox:?}"; rm -r "${sandbox:?}"' EXIT

# A repository that passes, and then whatever the function does to it.
check() {
  local repository="$sandbox/$1"
  mkdir -p "$repository/scripts" "$repository/Sources"
  cp "$PROJECT_DIR/scripts/security-check.sh" "$repository/scripts/"
  cp "$PROJECT_DIR/Info.plist" "$PROJECT_DIR/build.sh" "$repository/"
  print -r -- '// Process the picture first.
let greeting = "Hello"; list.append(contentsOf: [1])
let font = NSFont.system(size: 13), rows = await reader.read().rows, lines = text.lines' > "$repository/Sources/Pet.swift"
  git -C "$repository" init --quiet
  (cd "$repository" && eval "$2")
  "$repository/scripts/security-check.sh" >"$sandbox/$1.log" 2>&1
}
# They do not depend on each other, so all of them run at the same time.
problems=()
problem() {
  (! check "$1" "$2" || { echo "Security check: overlooked $1" >&2; exit 1; }) &
  problems+=($!)
}

if ! check "nothing" ":"; then
  echo "Security check: a clean repository must pass" >&2
  cat "$sandbox/nothing.log" >&2
  exit 1
fi
# Split, so that this file does not look like a leak itself.
problem "a token" 'print -r -- "gh""p_abcdefghijklmnopqrstuvwxyz0123456789" > notes.md'
problem "a private key" 'print -r -- "-----BEGIN RSA PRIVATE"" KEY-----" > notes.md'
problem "an environment file" ': > .env'
problem "a source photo" ': > photo.JPG'
problem "a file that cannot be read" ': > notes.md; chmod 000 notes.md'
problem "missing sources" 'mv Sources Elsewhere'
problem "a broken script" 'print "if" > scripts/broken.sh'
for call in 'URLSession.shared.dataTask(with: url)' 'let socket = NWConnection(to: host)' 'import WebKit' \
  'let page = try String(contentsOf: url)' 'let bytes = try Data(contentsOf: url)' \
  'let picture = NSImage(contentsOf: url)' 'let task = Process()' 'let bytes = try Data.init(contentsOf: url)' \
  'let bytes: Data = try .init(contentsOf: url)' 'let stream = InputStream(url: url)' 'let task = Process.init()' \
  'let task: Process = .init()' 'let pages = PDFDocument(url: url)' 'let bytes = try Data (contentsOf: url)' \
  'let task = Foundation.Process()' 'try Process.run(url, arguments: [])' 'for try await byte in url.resourceBytes {}' \
  'for try await line in url.lines {}' 'for try await line in page.lines {}' 'let lines = URL(string: address)!, first = url.lines.first' 'system("curl example.com")' 'Darwin.system("curl example.com")' \
  'execv("/usr/bin/curl", arguments)' 'let task = try NSUserUnixTask(url: script)' 'let script = OSAScript(source: text)' \
  'let host = socket(AF_INET, SOCK_STREAM, 0)'; do
  problem "$call" "print -r -- '$call' >> Sources/Pet.swift"
done
failed=0
for problem in "${problems[@]}"; do wait "$problem" || failed=1; done
(( failed == 0 )) || exit 1

echo "Security check: finds secrets, photos, network calls, and files it could not check."
