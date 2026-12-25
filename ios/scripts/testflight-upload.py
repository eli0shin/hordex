#!/usr/bin/env python3
"""Hordex's uploads to TestFlight, through App Store Connect's API. Runs on Linux and a Mac.

testflight-upload.py --build-number: prints the build number for the checked-out commit: its commit
  time, UTC, with .1, .2 and so on after it when that number is taken. So builds sort in the order
  their commits merged, whenever they are built. Prints nothing when TestFlight already has a build
  of a newer commit.
testflight-upload.py <ipa>: uploads the build and prints the upload's ID.
testflight-upload.py --wait <upload ID>: waits for Apple to process the build and fails unless Apple
  accepts it.

Environment: APP_STORE_CONNECT_API_KEY_ID, APP_STORE_CONNECT_API_ISSUER_ID and
APP_STORE_CONNECT_API_KEY_P8 (the .p8 file's contents).
"""

import base64
import datetime
import json
import os
import pathlib
import plistlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

API = os.environ.get("APP_STORE_CONNECT_API_URL", "https://api.appstoreconnect.apple.com")
POLL_SECONDS = float(os.environ.get("TESTFLIGHT_POLL_SECONDS", "20"))
PROCESSING_SECONDS = float(os.environ.get("TESTFLIGHT_PROCESSING_SECONDS", "2400"))
BUNDLE_ID = "com.eli0shin.hordex"


def say(message):
    print(f"testflight-upload: {message}", file=sys.stderr, flush=True)


def fail(message):
    sys.exit(f"testflight-upload: {message}")


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def raw_signature(der):
    # ES256 in a JWT is r and s as 32 bytes each; openssl writes them as a DER sequence.
    def integer(at):
        length = der[at + 1]
        return int.from_bytes(der[at + 2 : at + 2 + length], "big"), at + 2 + length

    r, after = integer(2)
    s, _ = integer(after)
    return r.to_bytes(32, "big") + s.to_bytes(32, "big")


def token():
    now = int(time.time())
    header = {"alg": "ES256", "kid": os.environ["APP_STORE_CONNECT_API_KEY_ID"], "typ": "JWT"}
    claims = {
        "iss": os.environ["APP_STORE_CONNECT_API_ISSUER_ID"],
        "iat": now,
        "exp": now + 600,
        "aud": "appstoreconnect-v1",
    }
    signed = b".".join(b64url(json.dumps(part).encode()) for part in (header, claims))
    with tempfile.NamedTemporaryFile("w", suffix=".p8") as key:
        key.write(os.environ["APP_STORE_CONNECT_API_KEY_P8"].strip() + "\n")
        key.flush()
        result = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key.name], input=signed, capture_output=True
        )
    if result.returncode != 0:
        fail("APP_STORE_CONNECT_API_KEY_P8 is not an App Store Connect API key")
    return (signed + b"." + b64url(raw_signature(result.stdout))).decode()


def send(request, attempts):
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(request, timeout=300) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            detail = error.read().decode(errors="replace")
            if error.code < 500 and error.code != 429 or attempt == attempts:
                return fail(f"{request.method} {request.full_url.split('?')[0]}: HTTP {error.code}\n{detail}")
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            if attempt == attempts:
                return fail(f"{request.method} {request.full_url.split('?')[0]}: {error}")
        time.sleep(min(POLL_SECONDS, 5 * attempt))


def api(method, path, query=None, body=None):
    url = f"{API}/v1/{path}" + (f"?{urllib.parse.urlencode(query)}" if query else "")
    request = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None)
    request.add_header("Authorization", f"Bearer {token()}")
    request.add_header("Content-Type", "application/json")
    return json.loads(send(request, attempts=1 if method == "POST" else 5))


def find_app(bundle_id):
    apps = api("GET", "apps", {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId,name"})["data"]
    # The filter also matches bundle IDs this one is a prefix of.
    for app in apps:
        if app["attributes"]["bundleId"] == bundle_id:
            return app
    return fail(f"App Store Connect has no app {bundle_id} this key can see")


def app_info(path):
    with zipfile.ZipFile(path) as ipa:
        plists = [name for name in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)]
        if len(plists) != 1:
            fail(f"{path} holds {len(plists)} apps, not one")
        info = plistlib.loads(ipa.read(plists[0]))
    if info["CFBundleIdentifier"] != BUNDLE_ID:
        fail(f"{path} is {info['CFBundleIdentifier']}, not {BUNDLE_ID}")
    if info.get("TFInternalTestingOnly") is not True:
        fail(f"{path} isn't marked for internal testing only")
    return info["CFBundleShortVersionString"], info["CFBundleVersion"]


def upload(path, app, version, build):
    with open(path, "rb") as f:
        ipa = f.read()
    created = api("POST", "buildUploads", body={"data": {
        "type": "buildUploads",
        "attributes": {"cfBundleShortVersionString": version, "cfBundleVersion": build, "platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}},
    }})["data"]
    file = api("POST", "buildUploadFiles", body={"data": {
        "type": "buildUploadFiles",
        "attributes": {
            "assetType": "ASSET",
            "fileName": os.path.basename(path),
            "fileSize": len(ipa),
            "uti": "com.apple.ipa",
        },
        "relationships": {"buildUpload": {"data": {"type": "buildUploads", "id": created["id"]}}},
    }})["data"]
    operations = file["attributes"]["uploadOperations"]
    sent = sum(part["length"] for part in operations)
    if sent != len(ipa):
        fail(f"App Store Connect asked for {sent} bytes of an IPA of {len(ipa)}")
    for number, part in enumerate(operations, 1):
        say(f"uploading part {number} of {len(operations)}")
        chunk = ipa[part["offset"] : part["offset"] + part["length"]]
        request = urllib.request.Request(part["url"], method=part["method"], data=chunk)
        for header in part.get("requestHeaders") or []:
            request.add_header(header["name"], header["value"])
        send(request, attempts=5)
    api("PATCH", f"buildUploadFiles/{file['id']}", body={"data": {
        "type": "buildUploadFiles",
        "id": file["id"],
        "attributes": {"uploaded": True},
    }})
    return created["id"]


def wait(upload_id):
    """The builds Apple made of the upload, once it has processed them."""
    deadline = time.monotonic() + PROCESSING_SECONDS
    while True:
        answer = api("GET", f"buildUploads/{upload_id}", {"include": "build"})
        state = answer["data"]["attributes"]["state"]
        builds = [item["attributes"] for item in answer.get("included") or [] if item["type"] == "builds"]
        processing = [build.get("processingState") for build in builds]
        if state["state"] in ("FAILED", "COMPLETE"):
            for warning in state.get("warnings") or []:
                say(f"warning: {warning.get('code')}: {warning.get('description')}")
        if state["state"] == "FAILED" or "FAILED" in processing or "INVALID" in processing:
            errors = [f"{e.get('code')}: {e.get('description')}" for e in state.get("errors") or []]
            fail("App Store Connect rejected the build\n" + "\n".join(errors))
        if state["state"] == "COMPLETE" and builds and all(each == "VALID" for each in processing):
            return builds
        if time.monotonic() > deadline:
            fail(
                f"App Store Connect hasn't finished with the build after {PROCESSING_SECONDS / 60:.0f} minutes "
                f"({state['state']}); look in TestFlight for what became of it"
            )
        time.sleep(POLL_SECONDS)


def parts(number):
    # Apple drops leading zeros, and a missing part counts as zero.
    return tuple(int(part) for part in (number.split(".") + ["0", "0"])[:3])


def next_build(app, commit_time):
    """The commit's next free build number, or None when TestFlight has a newer commit's build."""
    number = f"{commit_time:%Y%m%d}.{int(f'{commit_time:%H%M%S}')}"
    # The 200 newest of each; the highest numbers are always among them.
    builds = api("GET", "builds", {
        "filter[app]": app["id"], "sort": "-uploadedDate", "limit": 200, "fields[builds]": "version",
    })["data"]
    uploads = api("GET", f"apps/{app['id']}/buildUploads", {"sort": "-uploadedDate", "limit": 200})["data"]
    there = [parts(build["attributes"]["version"]) for build in builds]
    taken = list(there)
    for upload in uploads:
        attributes = upload["attributes"]
        taken.append(parts(attributes["cfBundleVersion"]))
        if attributes["state"]["state"] in ("PROCESSING", "COMPLETE"):
            there.append(parts(attributes["cfBundleVersion"]))
    commit = parts(number)[:2]
    newer = [each for each in there if each[:2] > commit]
    if newer:
        say(f"TestFlight already has {'.'.join(map(str, max(newer)))}, from a newer commit than {number}")
        return None
    used = [each[2] for each in taken if each[:2] == commit]
    return f"{number}.{max(used) + 1}" if used else number


def main():
    waiting = len(sys.argv) == 3 and sys.argv[1] == "--wait"
    if not waiting and (len(sys.argv) != 2 or sys.argv[1].startswith("-") and sys.argv[1] != "--build-number"):
        sys.exit(__doc__)
    if waiting:
        for item in wait(sys.argv[2]):
            audience = item.get("buildAudienceType")
            if audience != "INTERNAL_ONLY":
                fail(f"the build is in TestFlight as {audience}, not INTERNAL_ONLY")
            say(f"processed: TestFlight has Hordex build {item['version']}")
        return
    if sys.argv[1] == "--build-number":
        seconds = subprocess.run(
            ["git", "show", "-s", "--format=%ct", "HEAD"], cwd=pathlib.Path(__file__).parent,
            check=True, capture_output=True, text=True,
        ).stdout
        number = next_build(find_app(BUNDLE_ID), datetime.datetime.fromtimestamp(int(seconds), datetime.timezone.utc))
        if number:
            print(number)
        return
    path = sys.argv[1]
    version, build = app_info(path)
    print(upload(path, find_app(BUNDLE_ID), version, build))
    say(f"uploaded Hordex {version} ({build})")


if __name__ == "__main__":
    main()
