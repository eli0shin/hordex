#!/usr/bin/env bash
# linux-build.sh <device|simulator> <out>: builds the app on Linux and writes <out>/HEX.app,
# unsigned: a release build for an iPhone, or a debug one for the simulator with its unit tests
# inside. Needs what .github/actions/ios-linux sets up. Builds the Swift packages only when
# linux/packages doesn't have them. linux-build.sh <device|simulator> --packages: does only that.
set -euo pipefail

case "${1:-}" in
  device) build=(--triple arm64-apple-ios --configuration release) ;;
  simulator) build=(--triple arm64-apple-ios-simulator --configuration debug) ;;
  *) echo "usage: $0 <device|simulator> <out | --packages>" >&2; exit 2 ;;
esac
[ $# = 2 ] || { echo "usage: $0 <device|simulator> <out | --packages>" >&2; exit 2; }
kind=$1
if [ "$2" = --packages ]; then
  out=
else
  mkdir -p "$2"
  out=$(cd "$2" && pwd)
fi
cd "$(dirname "$0")/.."
: "${XTL_XCODE_APP:?names the Xcode.app xtool builds with}"

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# xtool_build <folder>: builds the project there and sets app to what it made.
xtool_build() {
  local start=$SECONDS code=0
  # A build in CI once hung. One takes about 5 minutes.
  (cd "$1" && exec timeout --signal=KILL --foreground 15m xtool dev build "${build[@]}") > "$log" 2>&1 || code=$?
  if [ "$code" = 137 ]; then
    echo "linux-build.sh: xtool was killed, after $((SECONDS - start)) s. Its last progress, and what still runs:" >&2
    tr '\r' '\n' < "$log" | { grep -aoE '\[[0-9.]+%\].*' || true; } | tail -5 | cut -c1-200 >&2
    ps -eo pid,ppid,etimes,time,stat,wchan:20,comm --sort=etimes >&2
    for pid in $(pgrep swift-frontend); do
      echo "$pid: $(tr '\0' '\n' < "/proc/$pid/cmdline" | grep -A1 -xE -- '-module-name|-c|-emit-module|-compile-module-from-interface' | cut -c1-120 | tr '\n' ' ')" >&2
    done
    exit 1
  elif [ "$code" != 0 ]; then
    # Hordex's logs are public and Apple's SDK isn't: only errors, and none of the SDK's own lines.
    tr '\r' '\n' < "$log" | awk -v sdk="$XTL_XCODE_APP" '
      index($0, sdk) { shown = 0; next }
      /^[^\/ ][^ ]*:[0-9]+:[0-9]+: / { shown = 0; next } # A declaration in a module: AppIntents.AppIntent:2:16:
      !/^ *[0-9]* *\|/ && /error:|Error:/ { shown = 20 } # Not where a code snippet repeats the message.
      /warning:|^(.\[2K)?\[[0-9.]+%\]/ { shown = 0 }
      shown-- > 0' | head -300 >&2
    echo "linux-build.sh: xtool failed" >&2
    exit 1
  fi
  app=$(cd "$1" && realpath "$(tr '\r' '\n' < "$log" | sed -n 's/^Wrote to //p' | tail -1)")
  [ -d "$app" ] || { echo "linux-build.sh: xtool named no app" >&2; exit 1; }
  echo "Built $(basename "$app") for $kind in $((SECONDS - start)) s."
}

revisions() { python3 -I -c 'import json, sys; print(sorted((p["identity"], p["state"]["revision"]) for p in json.load(open(sys.argv[1]))["pins"]))' "$1"; }

if [ ! -d "linux/packages/$kind" ]; then
  packages=linux/packages-project
  rm -rf "$packages"
  scripts/linux-packages.py project "$kind" "$packages"
  xcodegen generate --quiet --spec "$packages/project.yml"
  pins=$packages/Packages.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
  mkdir -p "$(dirname "$pins")"
  cp Package.resolved "$pins"
  xtool_build "$packages"
  [ "$(revisions "$pins")" = "$(revisions Package.resolved)" ] ||
    { echo "linux-build.sh: xtool built other package versions than Package.resolved's: $(revisions "$pins")" >&2; exit 1; }
  scripts/linux-packages.py collect "$kind" "$packages"
  rm -rf "$packages"
fi
[ -n "$out" ] || exit 0

scripts/linux-app.py project "$kind"
xcodegen generate --quiet --spec project-linux.yml
../scripts/audit-ios-privacy.sh --source-only
printf 'version: 1\nscheme: HEXMobile\nskipLSP: true\n' > xtool.yml
xtool_build .

rm -rf "$out/HEX.app"
cp -R "$app" "$out/HEX.app"
scripts/linux-app.py assemble "$out/HEX.app" "$kind"
[ "$kind" = simulator ] || ../scripts/audit-ios-privacy.sh "$out/HEX.app"
