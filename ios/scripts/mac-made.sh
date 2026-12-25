#!/bin/bash
# mac-made.sh: remakes ios/mac-made, the parts of the app that only Apple's tools on a Mac can
# make and the Linux build copies in: the compiled shader, icon and images, App Intents and Siri
# data and the shortcuts' translated phrases. Needs Xcode, its Metal toolchain and XcodeGen.
# Commit what it changes.
#
# mac-made.sh --check: fails when something those parts are made from has changed since. Runs
# anywhere.
set -euo pipefail

case "$*" in "" | --check) ;; *) echo "usage: $0 [--check]" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."

# Every file the parts are made from, and the settings in project.yml that go into them.
inputs() {
  local sources="HEXMobile HEXShared HEXActivity HEXKeyboard HEXWidgets"
  # shellcheck disable=SC2086
  {
    find AppIcon.icon -type f ! -name .DS_Store
    find $sources -type f ! -name .DS_Store \
      \( -name '*.metal' -o -path '*.xcassets/*' -o -name AppShortcuts.xcstrings \)
    grep -rl --include='*.swift' 'import AppIntents' $sources
  } | LC_ALL=C sort | while IFS= read -r file; do shasum -a 256 "$file"; done
  echo "$(grep -E '^ +(iOS|ASSETCATALOG_[A-Z_]+|PRODUCT_BUNDLE_IDENTIFIER|TARGETED_DEVICE_FAMILY|CFBundleDisplayName):' project.yml | shasum -a 256 | cut -d' ' -f1)  project.yml (deployment target, asset catalog settings, bundle IDs, names and device families)"
}

if [ "${1:-}" = --check ]; then
  if ! changed=$(diff mac-made/inputs.sha256 <(inputs)); then
    echo "$changed" | sed -nE 's/^[<>] [0-9a-f]+  //p' | sort -u >&2
    echo "mac-made.sh: ios/mac-made is out of date: the inputs above changed. Run ios/scripts/mac-made.sh on a Mac and commit what it changes." >&2
    exit 1
  fi
  echo "ios/mac-made is up to date."
  exit 0
fi

[ "$(uname -s)" = Darwin ] || { echo "mac-made.sh: needs a Mac with Xcode" >&2; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hordex-mac-made.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

ci_scripts/ci_post_clone.sh
xcodebuild archive -quiet -project HEXMobile.xcodeproj -scheme HEXMobile -configuration Release \
  -destination generic/platform=iOS -derivedDataPath "$tmp/build" -archivePath "$tmp/HEX.xcarchive" \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO

built="$tmp/HEX.xcarchive/Products/Applications/HEX.app"
keyboard=PlugIns/HEXKeyboard.appex widgets=PlugIns/HEXWidgets.appex
made="$tmp/mac-made"
mkdir -p "$made"/app/{$keyboard,$widgets} "$made"/simulator/$keyboard
cp "$built"/Assets.car "$built"/AppIcon*.png "$made/app/"
cp -R "$built/Metadata.appintents" "$made/app/"
cp -R "$built/$widgets/Metadata.appintents" "$made/app/$widgets/"
for file in "$built"/*.lproj/{nlu.appintents,AppShortcuts.strings}; do
  [ -e "$file" ] || continue
  language=$(basename "$(dirname "$file")")
  mkdir -p "$made/app/$language"
  cp -R "$file" "$made/app/$language/"
done
cp "$built/default.metallib" "$made/app/"
cp "$built/$keyboard/default.metallib" "$made/app/$keyboard/"
# The simulator takes shaders of its own.
deployment=$(sed -nE 's/^ +iOS: "([0-9.]+)"$/\1/p' project.yml)
xcrun -sdk iphonesimulator metal -target "air64-apple-ios$deployment-simulator" \
  HEXShared/*.metal -o "$made/simulator/default.metallib"
cp "$made/simulator/default.metallib" "$made/simulator/$keyboard/"
inputs > "$made/inputs.sha256"

rm -rf mac-made
mv "$made" mac-made
echo "Remade ios/mac-made. Commit what changed."
