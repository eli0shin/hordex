#!/usr/bin/env python3
"""sign-ipa.py <HEX.app> <build number> <out.ipa>: signs what linux-build.sh made, for TestFlight's
internal testers. It changes the app in place. Needs openssl, zip and rcodesign, so no Mac.

Environment: APPLE_TEAM_ID, APPLE_DISTRIBUTION_CERTIFICATE_BASE64 (a .p12),
APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD, and an App Store profile per target in
APP_STORE_PROVISIONING_PROFILE_{APP,KEYBOARD,WIDGETS}_BASE64.
"""
import base64
import binascii
import datetime
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

BUNDLE = "com.eli0shin.hordex"
IOS = pathlib.Path(__file__).resolve().parent.parent
# Each part's secret, place in the app, bundle ID and entitlements.
PARTS = [
    ("APP", "", BUNDLE, "HEXMobile/HEXMobile.entitlements"),
    ("KEYBOARD", "PlugIns/HEXKeyboard.appex", f"{BUNDLE}.keyboard", "HEXKeyboard/HEXKeyboard.entitlements"),
    ("WIDGETS", "PlugIns/HEXWidgets.appex", f"{BUNDLE}.widgets", None),
]


def fail(message):
    sys.exit(f"sign-ipa: {message}")


def secret(name):
    return os.environ.get(name) or fail(f"{name} is not set")


def decoded(name):
    try:
        return base64.b64decode("".join(secret(name).split()), validate=True)
    except binascii.Error:
        return fail(f"{name} is not base64")


def openssl(*args, **options):
    return subprocess.run(["openssl", *args], capture_output=True, **options)


def certificate(folder, team):
    """Writes the certificate and its key as PEM, and returns the certificate as DER."""
    p12 = folder / "certificate.p12"
    p12.write_bytes(decoded("APPLE_DISTRIBUTION_CERTIFICATE_BASE64"))
    env = os.environ | {"P12_PASSWORD": secret("APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD")}
    for name, wanted in (("certificate.pem", ["-nokeys", "-clcerts"]), ("key.pem", ["-nocerts", "-nodes"])):
        # OpenSSL 3 needs -legacy for the ciphers Keychain Access uses; LibreSSL has no such flag.
        for legacy in ([], ["-legacy"]):
            result = openssl("pkcs12", *legacy, "-in", str(p12), "-passin", "env:P12_PASSWORD", *wanted, env=env)
            if result.returncode == 0:
                break
        else:
            fail("the distribution certificate did not open: check APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD")
        (folder / name).write_bytes(result.stdout)
    pem = str(folder / "certificate.pem")
    subject = openssl("x509", "-in", pem, "-noout", "-subject", "-nameopt", "multiline,utf8").stdout.decode()
    name = re.search(r"commonName *= *(.*)", subject)
    if not name or not re.fullmatch(rf"Apple Distribution: .* \({re.escape(team)}\)", name[1]):
        fail(f"the certificate isn't team {team}'s Apple Distribution certificate")
    if openssl("x509", "-in", pem, "-noout", "-checkend", "0").returncode:
        fail("the distribution certificate has expired")
    return openssl("x509", "-in", pem, "-outform", "DER").stdout


def profile(part, folder, der, wanted):
    """The part's profile, once it allows everything the part is about to be signed with."""
    name = f"APP_STORE_PROVISIONING_PROFILE_{part}_BASE64"
    data = decoded(name)
    file = folder / "profile"
    file.write_bytes(data)
    result = openssl("smime", "-verify", "-noverify", "-inform", "DER", "-in", str(file))
    if result.returncode:
        fail(f"{name} is not a provisioning profile")
    content = plistlib.loads(result.stdout)
    for key, value in wanted.items():
        allowed = content["Entitlements"].get(key)
        if not (set(value) <= set(allowed or []) if isinstance(value, list) else allowed == value):
            fail(f"{name} allows {key} {allowed!r}, not {value!r}")
    if "ProvisionedDevices" in content or content.get("ProvisionsAllDevices"):
        fail(f"{name} is not for the App Store")
    if der not in content["DeveloperCertificates"]:
        fail(f"{name} wasn't made with this distribution certificate")
    if content["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        fail(f"{name} expired on {content['ExpirationDate']}")
    return data


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    app, build, ipa = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2], pathlib.Path(sys.argv[3]).resolve()
    if not re.fullmatch(r"\d+(\.\d+){0,2}", build):
        fail(f"{build!r} is not a build number")
    team = secret("APPLE_TEAM_ID")
    if not shutil.which("rcodesign"):
        fail("needs rcodesign")
    extensions = {str(path.relative_to(app)) for path in app.glob("PlugIns/*")}
    if extensions != {place for _, place, _, _ in PARTS if place}:
        fail(f"the app holds {sorted(extensions)}; each extension needs a line in PARTS and a profile")

    with tempfile.TemporaryDirectory() as temporary: # Only this user can read it.
        folder = pathlib.Path(temporary)
        der = certificate(folder, team)
        entitlements = []
        for part, place, bundle, file in PARTS:
            wanted = {
                "application-identifier": f"{team}.{bundle}",
                "com.apple.developer.team-identifier": team,
                "beta-reports-active": True,
                "get-task-allow": False,
            } | (plistlib.loads((IOS / file).read_bytes()) if file else {})
            (app / place / "embedded.mobileprovision").write_bytes(profile(part, folder, der, wanted))
            (folder / f"{part}.plist").write_bytes(plistlib.dumps(wanted))
            entitlements += ["--entitlements-xml-file", f"{place}:{folder / part}.plist" if place else f"{folder / part}.plist"]
            info = plistlib.loads((app / place / "Info.plist").read_bytes())
            if info["CFBundleIdentifier"] != bundle:
                fail(f"{place or app.name} is {info['CFBundleIdentifier']}, not {bundle}")
            info["CFBundleVersion"] = build
            if not place:
                info["TFInternalTestingOnly"] = True
            (app / place / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
        for old in list(app.rglob("_CodeSignature")):
            shutil.rmtree(old)
        subprocess.run(
            ["rcodesign", "sign", "--pem-file", str(folder / "certificate.pem"), "--pem-file", str(folder / "key.pem"),
             "--team-name", team, "--timestamp-url", "none", *entitlements, str(app)],
            check=True, stdout=sys.stderr,
        )
        for _, place, _, _ in PARTS:
            binary = app / place / plistlib.loads((app / place / "Info.plist").read_bytes())["CFBundleExecutable"]
            subprocess.run(["rcodesign", "verify", str(binary)], check=True, stdout=sys.stderr)
        payload = folder / "Payload"
        payload.mkdir()
        shutil.copytree(app, payload / "HEX.app", symlinks=True)
        ipa.unlink(missing_ok=True)
        subprocess.run(["zip", "-qry", str(ipa), "Payload"], cwd=folder, check=True)
    print(ipa)


if __name__ == "__main__":
    main()
