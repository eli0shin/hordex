#!/usr/bin/env bash
# linux-test.sh <dir with the simulator's HEX.app> <out> <shard>/<shards>: runs one shard of the
# app's unit tests (frostline-shards.txt) on arm64 Linux in Frostline and writes <out>/junit.xml.
# The tests in frostline-skips.txt are left out.
set -euo pipefail

[ $# = 3 ] || { echo "usage: $0 <dir with HEX.app> <out> <shard>/<shards>" >&2; exit 2; }
app=$(cd "$1" && pwd)/HEX.app
mkdir -p "$2"
out=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."

products=$(mktemp -d)
trap 'rm -rf "$products"' EXIT
mkdir "$products/Debug-iphonesimulator"
cp -R "$app" "$products/Debug-iphonesimulator/"
scripts/linux-app.py xctestrun "$products/HEXMobile.xctestrun" "$3"

# The tests read some sources and fixtures where they were compiled.
root=$(cd .. && pwd)
paths=()
for path in "$root"/ios/HEX{Mobile,MobileTests,Shared,Activity,Keyboard,Widgets} "$root"/{tests/fixtures,src/dictation/cleanup}; do
  paths+=(--same-path "$path")
done
code=0
(cd "$out" && frostline test xctest "$products" "${paths[@]}" --minutes 20 --junit "$out/junit.xml" --json > "$out/result.json") || code=$?
python3 -I - "$out/junit.xml" <<'PY' | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
import collections, sys
import xml.etree.ElementTree as ET
counts = collections.Counter()
for case in ET.parse(sys.argv[1]).iter("testcase"):
    bad = [item for item in case if item.tag in ("failure", "error")]
    counts["failed" if bad else "skipped" if case.find("skipped") is not None else "passed"] += 1
    for item in bad:
        print(f"- **{case.get('classname')}/{case.get('name')}** {(item.get('message') or item.text or '').strip()}")
print(f"\n{counts['passed']} tests passed, {counts['failed']} failed, {counts['skipped']} skipped themselves.")
PY
exit "$code"
