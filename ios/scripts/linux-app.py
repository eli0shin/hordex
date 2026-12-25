#!/usr/bin/env python3
"""What building on Linux needs beside XcodeGen and xtool. Run from ios/, by linux-build.sh and
linux-test.sh.

linux-app.py project <device|simulator>: writes project-linux.yml, project.yml as Linux can build it.
linux-app.py assemble <HEX.app> <device|simulator>: adds mac-made/ to the app xtool built.
linux-app.py xctestrun <file>: writes what Xcode's build-for-testing would, with the tests in
frostline-skips.txt left out.
"""
import os
import pathlib
import plistlib
import shutil
import sys

# What XcodeGen puts in every Info.plist beside the properties in project.yml.
XCODEGEN_KEYS = {
    "CFBundleDevelopmentRegion", "CFBundleExecutable", "CFBundleIdentifier", "CFBundleInfoDictionaryVersion",
    "CFBundleName", "CFBundlePackageType", "CFBundleShortVersionString", "CFBundleVersion",
}


def left_out(folder):
    """The files under a source folder that mac-made/ and the Info.plists written here stand in for."""
    return sorted(
        str(path.relative_to(folder)) for path in pathlib.Path(folder).rglob("*")
        if path.suffix == ".metal" or path.name in ("AppShortcuts.xcstrings", "Info.plist")
    )


def linux_sources(sources):
    for source in sources:
        source = {"path": source} if isinstance(source, str) else source
        if source["path"].endswith(".icon"):
            continue
        if os.path.isdir(source["path"]) and "type" not in source:
            excludes = source.get("excludes", []) + [name for name in left_out(source["path"]) if name not in source.get("excludes", [])]
            if excludes:
                source = source | {"excludes": excludes}
        yield source


def project(kind):
    import yaml  # Only this needs it.

    spec = yaml.safe_load(pathlib.Path("project.yml").read_text())
    targets = spec["targets"]
    plists = pathlib.Path("linux")
    plists.mkdir(exist_ok=True)
    for name, target in targets.items():
        target["sources"] = list(linux_sources(target["sources"]))
        # XcodeGen crashes writing an Info.plist on Linux, so this writes the same one.
        info = target.pop("info", None)
        if info:
            committed = plistlib.loads(pathlib.Path(info["path"]).read_bytes())
            written = {key: value for key, value in committed.items() if key in XCODEGEN_KEYS} | info["properties"]
            path = plists / f"{name}-Info.plist"
            path.write_bytes(plistlib.dumps(written))
            target["settings"]["base"]["INFOPLIST_FILE"] = str(path)
    app = targets["HEXMobile"]
    # Assets.car and the icon come from mac-made/. Unset, XcodeGen would ask for AppIcon.
    app["settings"]["base"]["ASSETCATALOG_COMPILER_APPICON_NAME"] = ""
    # The privacy audit; linux-build.sh runs it on the assembled app.
    app.pop("postBuildScripts")
    if kind == "simulator":
        # xtool builds what a scheme builds, not what it tests.
        app.pop("scheme")
        spec["schemes"] = {"HEXMobile": {
            "build": {"targets": {"HEXMobile": "all", "HEXMobileTests": "all"}},
            "run": {"config": "Debug"},
        }}
    pathlib.Path("project-linux.yml").write_text(yaml.safe_dump(spec, sort_keys=False))


def assemble(app, kind):
    app = pathlib.Path(app)
    shutil.copytree("mac-made/app", app, dirs_exist_ok=True)
    if kind == "simulator":
        shutil.copytree("mac-made/simulator", app, dirs_exist_ok=True)
    # What Xcode adds for the icon and the translations.
    info = plistlib.loads((app / "Info.plist").read_bytes())
    icon = {"CFBundleIconName": "AppIcon"}
    info["CFBundleIcons"] = {"CFBundlePrimaryIcon": icon | {"CFBundleIconFiles": ["AppIcon60x60"]}}
    info["CFBundleIcons~ipad"] = {"CFBundlePrimaryIcon": icon | {"CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"]}}
    info["CFBundleLocalizations"] = sorted(path.stem for path in app.glob("*.lproj") if path.stem != "en")
    (app / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))


def skips():
    lines = (pathlib.Path(__file__).parent / "frostline-skips.txt").read_text().splitlines()
    for line in lines:
        if line.strip() and not line.startswith("#"):
            test, _, reason = line.partition(": ")
            if not reason.strip():
                sys.exit(f"frostline-skips.txt: {test} has no reason")
            suite, _, method = test.partition("/")
            if not any(f"func {method}(" in path.read_text() for path in pathlib.Path("HEXMobileTests").glob("*.swift")):
                sys.exit(f"frostline-skips.txt: there is no test {suite}/{method}")
            yield test


def xctestrun(path):
    products = "__TESTROOT__/Debug-iphonesimulator"
    frameworks = "__PLATFORMS__/iPhoneSimulator.platform/Developer"
    target = {
        "BlueprintName": "HEXMobileTests",
        "ProductModuleName": "HEXMobileTests",
        "IsAppHostedTestBundle": True,
        "TestHostBundleIdentifier": "com.eli0shin.hordex",
        "TestHostPath": f"{products}/HEX.app",
        "TestBundlePath": "__TESTHOST__/PlugIns/HEXMobileTests.xctest",
        "DependentProductPaths": [f"{products}/HEX.app", f"{products}/HEX.app/PlugIns/HEXMobileTests.xctest"],
        # Frostline ignores Xcode's own form, which has no module.
        "SkipTestIdentifiers": [f"HEXMobileTests.{test}" for test in skips()],
        "TestingEnvironmentVariables": {
            "DYLD_FRAMEWORK_PATH": f"{products}:{frameworks}/Library/Frameworks",
            "DYLD_LIBRARY_PATH": f"{products}:{frameworks}/usr/lib",
            "DYLD_INSERT_LIBRARIES": "__TESTHOST__/Frameworks/libXCTestBundleInject.dylib",
            "XCInjectBundleInto": "unused",
        },
    }
    pathlib.Path(path).write_bytes(plistlib.dumps({
        "HEXMobileTests": target,
        "__xctestrun_metadata__": {"FormatVersion": 1},
    }))


if __name__ == "__main__":
    commands = {"project": project, "assemble": assemble, "xctestrun": xctestrun}
    if len(sys.argv) < 3 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    commands[sys.argv[1]](*sys.argv[2:])
