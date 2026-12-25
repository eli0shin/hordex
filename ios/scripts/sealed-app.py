#!/usr/bin/env python3
"""The app one CI job builds and another signs (device) or tests (simulator). Artifacts here are public
and the app has pieces of Apple's SDK linked in, so it travels sealed with a key made from
XCODE_SDK_DEPLOY_KEY: only who can read the SDK can open it. Its name says what it is for and which
files it was built from, and it opens under no other name.

sealed-app.py name <device|simulator>: prints the artifact name for the checked-out files.
sealed-app.py seal <device|simulator> <HEX.app> <file>: seals the app.
sealed-app.py open <device|simulator> <file> <folder>: writes <folder>/HEX.app, or fails if it isn't
  that app.
sealed-app.py find <device|simulator>: looks for an app some pull request built from exactly these
  files. Prints run=<the run that has it> and tested=<true when all of that run passed>, or nothing.
sealed-app.py wait <device|simulator> <job>: waits until this run has the app, or fails when the job
  that builds it ended without it.

Environment: XCODE_SDK_DEPLOY_KEY to seal and open; GITHUB_REPOSITORY and GH_TOKEN to find and wait;
GITHUB_RUN_ID and GITHUB_RUN_ATTEMPT to wait.
"""
import io
import json
import os
import pathlib
import subprocess
import sys
import tarfile
import time

WORKFLOW = ".github/workflows/ios.yml"
NAMES = {"device": "ios-app", "simulator": "ios-simulator-app"}


def fail(message):
    sys.exit(f"sealed-app: {message}")


def name(kind):
    tree = subprocess.run(
        ["git", "rev-parse", "HEAD^{tree}"], cwd=pathlib.Path(__file__).parent, check=True, capture_output=True, text=True,
    ).stdout.strip()
    return f"{NAMES[kind]}-{tree}"


def cipher():
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from cryptography.hazmat.primitives.hashes import SHA256
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF

    secret = os.environ.get("XCODE_SDK_DEPLOY_KEY", "").strip() or fail("XCODE_SDK_DEPLOY_KEY is not set")
    return AESGCM(HKDF(SHA256(), 32, salt=None, info=b"hordex sealed app").derive(secret.encode()))


def seal(kind, app, file):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz", compresslevel=6) as tar:
        tar.add(app, "HEX.app")
    nonce = os.urandom(12)
    pathlib.Path(file).write_bytes(nonce + cipher().encrypt(nonce, data.getvalue(), name(kind).encode()))


def open_app(kind, file, folder):
    from cryptography.exceptions import InvalidTag

    sealed = pathlib.Path(file).read_bytes()
    try:
        data = cipher().decrypt(sealed[:12], sealed[12:], name(kind).encode())
    except InvalidTag:
        fail(f"{file} isn't the app built from these files, sealed with this key")
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as tar:
        tar.extractall(folder, filter="data")


def api(path):
    return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def find(kind):
    repo = f"repos/{os.environ['GITHUB_REPOSITORY']}/actions"
    found = None
    for artifact in api(f"{repo}/artifacts?name={name(kind)}&per_page=100")["artifacts"]: # Newest first.
        source = artifact["workflow_run"]
        # A fork's run can say anything about itself.
        if artifact["expired"] or source["head_repository_id"] != source["repository_id"]:
            continue
        run = api(f"{repo}/runs/{source['id']}")
        if run["event"] != "pull_request" or run["path"] != WORKFLOW:
            continue
        found = found or (run["id"], False)
        if run["conclusion"] == "success":
            found = (run["id"], True)
            break
    if found:
        print(f"run={found[0]}\ntested={str(found[1]).lower()}")


def wait(kind, job):
    run = f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/runs/{os.environ['GITHUB_RUN_ID']}"
    while True:
        # The jobs first: one that ends right after this has uploaded the app by the next request.
        jobs = api(f"{run}/attempts/{os.environ['GITHUB_RUN_ATTEMPT']}/jobs?per_page=100")["jobs"]
        ended = any(each["name"] == job and each["status"] == "completed" for each in jobs)
        if any(not each["expired"] for each in api(f"{run}/artifacts?name={name(kind)}")["artifacts"]):
            return
        if ended:
            fail(f"the job {job} ended and this run has no {name(kind)}")
        time.sleep(5)


if __name__ == "__main__":
    commands = {
        "name": (lambda kind: print(name(kind)), 1), "seal": (seal, 3), "open": (open_app, 3), "find": (find, 1), "wait": (wait, 2),
    }
    command, arguments = commands.get(sys.argv[1] if len(sys.argv) > 1 else "", (None, 0))
    if not command or len(sys.argv) != 2 + arguments or sys.argv[2] not in NAMES:
        sys.exit(__doc__)
    command(*sys.argv[2:])
