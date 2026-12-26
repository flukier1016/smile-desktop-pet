#!/bin/zsh
# Usage: scripts/benchmark.sh [baseline ref] [seconds per run] [runs]
# Compares the pet view in this checkout with an earlier version. No window is
# shown, so the numbers are process CPU only: WindowServer and GPU are excluded.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BASE_REF="${1:-v1.4.1}"
DURATION="${2:-8}"
RUNS="${3:-1}"
BUILD_DIR="$PROJECT_DIR/.build"
BASE_SHA=$(git -C "$PROJECT_DIR" rev-parse --verify --end-of-options "$BASE_REF^{commit}")
[[ "$DURATION" =~ '^[0-9]+$' ]] && (( DURATION >= 2 && DURATION <= 60 )) || {
  echo "Duration must be an integer from 2 to 60 seconds" >&2
  exit 1
}
[[ "$RUNS" =~ '^[0-9]+$' ]] && (( RUNS >= 1 && RUNS <= 10 )) || {
  echo "Runs must be an integer from 1 to 10" >&2
  exit 1
}
case "$(uname -m)" in
  arm64) target="arm64-apple-macos13.0" ;;
  x86_64) target="x86_64-apple-macos13.0" ;;
  *) echo "Unsupported architecture" >&2; exit 1 ;;
esac
mkdir -p "$BUILD_DIR"
work_dir=$(mktemp -d "$BUILD_DIR/benchmark.XXXXXX")
trap 'rm -r "$work_dir"' EXIT
mkdir "$work_dir/baseline" "$work_dir/current"

# Both versions get the same draw counter; nothing else in them changes.
instrument() {
  sed -e '/^@main$/d' \
    -e 's/override func draw(_ dirtyRect: NSRect) {/& benchmarkDraws += 1;/'
}
while IFS= read -r source; do
  [[ "$source" == *.swift ]] || continue
  git -C "$PROJECT_DIR" show "$BASE_SHA:$source" | instrument > "$work_dir/baseline/${source:t}"
done < <(git -C "$PROJECT_DIR" ls-tree -r --name-only "$BASE_SHA" -- Sources)
for source in "$PROJECT_DIR"/Sources/*.swift; do
  sed -e 's/override func draw(_ dirtyRect: NSRect) {/& benchmarkDraws += 1;/' \
    "$source" > "$work_dir/current/${source:t}"
done

compile() {
  local version="$1"; shift
  xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -O -D PET_TESTING "$@" \
    -target "$target" "$work_dir/$version"/*.swift "$PROJECT_DIR/Benchmarks/RenderBenchmark.swift" \
    -framework AppKit -framework QuartzCore -framework ScreenCaptureKit -framework Vision \
    -o "$BUILD_DIR/RenderBenchmark-$version"
}
# A version from before PetEnvironment has no way to be told that it is visible.
# It does not need one: it redraws 30 times a second whether visible or not.
baseline_flags=()
grep -qs 'struct PetEnvironment' "$work_dir"/baseline/*.swift || baseline_flags=(-D BASELINE)
both() {
  local pids=() version
  for version in baseline current; do "$1" "$version" "${@:2}" & pids+=($!); done
  for pid in "${pids[@]}"; do wait "$pid"; done
}
build_version() {
  if [[ "$1" == baseline ]]; then compile baseline "${baseline_flags[@]}"; else compile current; fi
}
sample() {
  "$BUILD_DIR/RenderBenchmark-$1" "$PROJECT_DIR/Assets/pet.png" "$2" "$DURATION" \
    >> "$BUILD_DIR/benchmark-$1.jsonl"
}
both build_version

# Each pair runs side by side, so both versions see the same background load.
for version in baseline current; do : > "$BUILD_DIR/benchmark-$version.jsonl"; done
for scenario in companion coding party hidden; do
  for (( run = 0; run < RUNS; run++ )); do both sample "$scenario"; done
done

python3 - "$BUILD_DIR" "$BASE_REF" <<'PYTHON'
import json, statistics, sys
build, base = sys.argv[1:]
rows = {}
for version in ("baseline", "current"):
    for line in open(f"{build}/benchmark-{version}.jsonl"):
        row = json.loads(line)
        rows.setdefault(row["scenario"], {}).setdefault(version, []).append(row)
def middle(samples, key): return statistics.median(s[key] for s in samples)
print(f"{'scenario':<10} {'version':<10} {'CPU %':>7} {'draws/s':>8} {'peak MiB':>9} {'animations':>11}")
for scenario, versions in rows.items():
    for version, samples in versions.items():
        print(f"{scenario:<10} {base if version == 'baseline' else 'current':<10} "
              f"{middle(samples, 'cpu_percent_one_core'):>7.2f} {middle(samples, 'draws_per_second'):>8.1f} "
              f"{middle(samples, 'peak_resident_mib'):>9.1f} {middle(samples, 'animations'):>11.0f}")
PYTHON
echo "Raw samples: $BUILD_DIR/benchmark-baseline.jsonl and $BUILD_DIR/benchmark-current.jsonl"
