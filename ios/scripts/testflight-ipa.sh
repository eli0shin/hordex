#!/bin/bash
# testflight-ipa.sh <out> <build number>: archives Hordex with Xcode, signs it for App Store
# Connect and writes <out>/HEX.ipa. CI builds on Linux instead (linux-build.sh); this is for
# uploading by hand (docs/releasing.md). Run ci_scripts/ci_post_clone.sh first. The certificate
# lives in a keychain made for this run; it and the profiles are gone when the script exits.
#
# Environment: APPLE_TEAM_ID, APPLE_DISTRIBUTION_CERTIFICATE_BASE64 (a .p12),
# APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD, and an App Store profile per target in
# APP_STORE_PROVISIONING_PROFILE_{APP,KEYBOARD,WIDGETS}_BASE64.
set -euo pipefail

die() { echo "testflight-ipa: $*" >&2; exit 1; }

[ $# = 2 ] && [ -n "$2" ] || { echo "usage: $0 <out> <build number>" >&2; exit 2; }
build_number=$2
for name in APPLE_TEAM_ID APPLE_DISTRIBUTION_CERTIFICATE_BASE64 APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD \
  APP_STORE_PROVISIONING_PROFILE_{APP,KEYBOARD,WIDGETS}_BASE64; do
  [ -n "${!name:-}" ] || die "$name is not set"
done
mkdir -p "$1"
out=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."

tmp=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hordex-testflight.XXXXXX")
keychain="$tmp/signing.keychain-db"
installed=()
cleanup() {
  security delete-keychain "$keychain" 2>/dev/null || true # Also leaves the search list.
  [ ${#installed[@]} = 0 ] || rm -f "${installed[@]}"
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

(umask 077 && printf '%s' "$APPLE_DISTRIBUTION_CERTIFICATE_BASE64" | base64 -D > "$tmp/certificate.p12") ||
  die "APPLE_DISTRIBUTION_CERTIFICATE_BASE64 is not base64"
password=$(uuidgen)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$tmp/certificate.p12" -k "$keychain" -f pkcs12 -P "$APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD" \
  -T /usr/bin/codesign > /dev/null || die "the distribution certificate did not import"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" > /dev/null
# Xcode finds identities only in the search list. Its paths can hold spaces.
keychains=()
while IFS= read -r line; do keychains+=("$line"); done < <(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/')
security list-keychains -d user -s "$keychain" ${keychains[@]+"${keychains[@]}"}
grep -q "\"Apple Distribution: .*($APPLE_TEAM_ID)\"" <<< "$(security find-identity -v -p codesigning "$keychain")" ||
  die "no valid Apple Distribution identity for team $APPLE_TEAM_ID; the certificate may have expired"

profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
install_profile() { # <secret> <bundle id>; sets $uuid
  local file="$tmp/$1.mobileprovision" plist="$tmp/$1.plist" id
  printf '%s' "${!1}" | base64 -D > "$file" || die "$1 is not base64"
  security cms -D -i "$file" -o "$plist" 2>/dev/null || die "$1 is not a provisioning profile"
  id=$(plutil -extract Entitlements.application-identifier raw -o - "$plist")
  [ "$id" = "$APPLE_TEAM_ID.$2" ] || die "$1 is for $id, not $APPLE_TEAM_ID.$2"
  uuid=$(plutil -extract UUID raw -o - "$plist")
  [ -e "$profiles/$uuid.mobileprovision" ] || installed+=("$profiles/$uuid.mobileprovision")
  cp "$file" "$profiles/$uuid.mobileprovision"
}
bundle=com.eli0shin.hordex
install_profile APP_STORE_PROVISIONING_PROFILE_APP_BASE64 $bundle
app_profile=$uuid
install_profile APP_STORE_PROVISIONING_PROFILE_KEYBOARD_BASE64 $bundle.keyboard
keyboard_profile=$uuid
install_profile APP_STORE_PROVISIONING_PROFILE_WIDGETS_BASE64 $bundle.widgets
widgets_profile=$uuid

# These settings reach every target, FluidAudio's too: each picks its own profile by target name.
xcodebuild archive -project HEXMobile.xcodeproj -scheme HEXMobile -configuration Release \
  -destination generic/platform=iOS -archivePath "$tmp/HEX.xcarchive" \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile \
  CURRENT_PROJECT_VERSION="$build_number" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  PROVISIONING_PROFILE_SPECIFIER='$(HORDEX_PROFILE_$(TARGET_NAME))' \
  HORDEX_PROFILE_HEXMobile="$app_profile" \
  HORDEX_PROFILE_HEXKeyboard="$keyboard_profile" \
  HORDEX_PROFILE_HEXWidgets="$widgets_profile"

cat > "$tmp/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key>
  <dict>
    <key>$bundle</key><string>$app_profile</string>
    <key>$bundle.keyboard</key><string>$keyboard_profile</string>
    <key>$bundle.widgets</key><string>$widgets_profile</string>
  </dict>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><true/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST
# The export runs rsync from PATH with flags only Apple's takes; Homebrew's would fail it.
PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive -archivePath "$tmp/HEX.xcarchive" -exportOptionsPlist "$tmp/export.plist" \
  -exportPath "$tmp/export"
mv "$tmp/export/HEX.ipa" "$out/HEX.ipa"
echo "$out/HEX.ipa"
