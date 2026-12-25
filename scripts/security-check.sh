#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
cd "$PROJECT_DIR"

# Inside <(…) a failing git would look like a repository without files.
file_list=$(mktemp "${TMPDIR:-/tmp}/rouyu-security-check.XXXXXX")
trap 'rm -f "$file_list"' EXIT
git ls-files -z --cached --others --exclude-standard > "$file_list"
[[ -s "$file_list" ]] || { echo "No files to check." >&2; exit 1; }

# grep says 1 for "not found" and more if it could not read everything. Only the first
# one is a clean result.
found() {
  local result=0
  LC_ALL=C grep -E -n "$@" || result=$?
  (( result <= 1 )) || { echo "Could not check every file." >&2; exit 1; }
  return $result
}

failed=0
scan_files=()
while IFS= read -r -d '' tracked_path; do
  case "${tracked_path:l}" in
    .env|*/.env|.env.*|*/.env.*|*.pem|*.key|*.p12|*.pfx|*.mobileprovision)
      echo "Forbidden sensitive file: $tracked_path" >&2
      failed=1
      ;;
    *.jpg|*.jpeg|*.heic|assets/original*)
      echo "Potential source photo must not be tracked: $tracked_path" >&2
      failed=1
      ;;
  esac

  if [[ -f "$tracked_path" ]]; then
    size=$(stat -f %z "$tracked_path")
    if (( size > 12582912 )); then
      echo "Tracked file exceeds 12 MiB: $tracked_path" >&2
      failed=1
    fi

    case "${tracked_path:l}" in
      scripts/security-check.sh|*.png|*.icns|*.dmg|*.zip)
        ;;
      *)
        scan_files+=("$tracked_path")
        ;;
    esac
  fi
done < "$file_list"

if (( failed != 0 )); then
  exit 1
fi

github_pattern='github'_'pat_[A-Za-z0-9_]{40,}|gh[pousr]_[A-Za-z0-9]{30,}'
openai_prefix='sk-'
openai_pattern="${openai_prefix}(proj-|live-)?[A-Za-z0-9_-]{24,}"
private_key_pattern='-----BEGIN[[:space:]][A-Z0-9[:space:]]*PRIVATE[[:space:]]KEY-----'

if found -i -e "$github_pattern" -e "$openai_pattern" -e "$private_key_pattern" -- "${scan_files[@]}"; then
  echo "Possible credential or private key found." >&2
  exit 1
fi

# Frameworks that talk to a network, initializers that also load from a web address, like
# Data(contentsOf:) or .init(url:), and ways to let another program do it.
network_pattern='URLSession|URLConnection|URLDownload|CFNetwork|CFHTTP|CFSocket|CFStream|WebSocket|getaddrinfo|AF_INET'
network_pattern+='|NW(Connection|Browser|Listener|PathMonitor)|WKWebView|MCSession|CKContainer'
network_pattern+='|import[[:space:]]+(Network|WebKit|CloudKit|MultipeerConnectivity)'
network_pattern+='|(^|[^A-Za-z])([A-Z][A-Za-z0-9]*|([A-Z][A-Za-z0-9]*)?\.init)[[:space:]]*\((contentsOf|url|byReferencing):'
network_pattern+='|\.resourceBytes|[uU](rl|RL)\)?\.lines|(^|[^A-Za-z])await[^=]*[[:space:]]in[[:space:]].*\.lines|(^|[^A-Za-z])(Process|NSTask)[[:space:]]*([^A-Za-z[:space:]]|$)'
network_pattern+='|posix_spawn|popen\(|(^|[^A-Za-z.]|Darwin\.)system[[:space:]]*\(|(^|[^A-Za-z])execv[a-zA-Z]*[[:space:]]*\('
network_pattern+='|NSAppleScript|OSAScript|NSUser[A-Za-z]*Task'
if found -R -e "$network_pattern" Sources; then
  echo "Network API found in app sources; update privacy and security review first." >&2
  exit 1
fi

for script in build.sh scripts/*.sh; do
  zsh -n "$script"
done

plutil -lint Info.plist >/dev/null
echo "Security check passed: no tracked secrets, source photos, or app network APIs."
