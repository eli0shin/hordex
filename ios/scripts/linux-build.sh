#!/usr/bin/env bash
# linux-build.sh <device|simulator> <out>: builds the app on Linux and writes <out>/HEX.app,
# unsigned: a release build for an iPhone, or a debug one for the simulator with its unit tests
# inside. Needs what .github/actions/ios-linux sets up.
set -euo pipefail

case "${1:-}" in
  device) build=(--triple arm64-apple-ios --configuration release) ;;
  simulator) build=(--triple arm64-apple-ios-simulator --configuration debug) ;;
  *) echo "usage: $0 <device|simulator> <out>" >&2; exit 2 ;;
esac
[ $# = 2 ] || { echo "usage: $0 <device|simulator> <out>" >&2; exit 2; }
kind=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."
: "${XTL_XCODE_APP:?names the Xcode.app xtool builds with}"

scripts/linux-app.py project "$kind"
xcodegen generate --quiet --spec project-linux.yml
pins=HEXMobile.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
mkdir -p "$(dirname "$pins")"
cp Package.resolved "$pins"
../scripts/audit-ios-privacy.sh --source-only

printf 'version: 1\nscheme: HEXMobile\nskipLSP: true\n' > xtool.yml
log=$(mktemp)
trap 'rm -f "$log"' EXIT
start=$SECONDS
if ! xtool dev build "${build[@]}" > "$log" 2>&1; then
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
app=$(tr '\r' '\n' < "$log" | sed -n 's/^Wrote to //p' | tail -1)
[ -d "$app" ] || { echo "linux-build.sh: xtool named no app" >&2; exit 1; }
echo "Built $(basename "$app") for $kind in $((SECONDS - start)) s."

revisions() { python3 -I -c 'import json, sys; print(sorted((p["identity"], p["state"]["revision"]) for p in json.load(open(sys.argv[1]))["pins"]))' "$1"; }
[ "$(revisions "$pins")" = "$(revisions Package.resolved)" ] ||
  { echo "linux-build.sh: xtool built other package versions than Package.resolved's: $(revisions "$pins")" >&2; exit 1; }

rm -rf "$out/HEX.app"
cp -R "$app" "$out/HEX.app"
scripts/linux-app.py assemble "$out/HEX.app" "$kind"
[ "$kind" = simulator ] || ../scripts/audit-ios-privacy.sh "$out/HEX.app"
