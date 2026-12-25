#!/usr/bin/env python3
"""What building on Linux needs beside XcodeGen and xtool. Run from ios/, by linux-build.sh and
linux-test.sh.

linux-app.py project <device|simulator>: writes project-linux.yml, project.yml as Linux can build it.
linux-app.py assemble <HEX.app> <device|simulator>: adds the extensions and mac-made/ to the app
xtool built.
linux-app.py xctestrun <file> <shard>/<shards>: writes what Xcode's build-for-testing would, for
the tests frostline-shards.txt gives that shard, with those in frostline-skips.txt left out.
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


EXTENSIONS = ("HEXKeyboard", "HEXWidgets")
PRODUCTS = {"device": "Release-iphoneos", "simulator": "Debug-iphonesimulator"}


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


def use_built_packages(spec, kind):
    """Has the targets link what linux-packages.py kept instead of building the packages."""
    kept = pathlib.Path("linux/packages") / kind
    modules = [kept / "modules", *sorted((kept / "include").iterdir())]
    # The tests import the packages too, and find them in the app.
    spec["settings"]["base"]["SWIFT_INCLUDE_PATHS"] = " ".join(["$(inherited)", *(f"$(SRCROOT)/{path}" for path in modules)])
    # All of each library, as when Xcode links a package: Swift finds some of it only at run time.
    link = ["-lc++"] + [f"-force_load $(SRCROOT)/{library}" for library in sorted(kept.glob("*.a"))]
    del spec["packages"]
    for target in spec["targets"].values():
        dependencies = target.get("dependencies", [])
        target["dependencies"] = [each for each in dependencies if "package" not in each]
        if target["dependencies"] != dependencies:
            base = target["settings"]["base"]
            base["OTHER_LDFLAGS"] = " ".join([base.get("OTHER_LDFLAGS", "$(inherited)"), *link])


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
    use_built_packages(spec, kind)
    app = targets["HEXMobile"]
    # Assets.car and the icon come from mac-made/. Unset, XcodeGen would ask for AppIcon.
    app["settings"]["base"]["ASSETCATALOG_COMPILER_APPICON_NAME"] = ""
    # The privacy audit; linux-build.sh runs it on the assembled app.
    app.pop("postBuildScripts")
    # A target waits until all it depends on has compiled, and the app needs nothing from its
    # extensions until assemble puts them in it. So all three compile at once.
    app["dependencies"] = [each for each in app["dependencies"] if not each.get("embed")]
    # xtool builds what a scheme builds, not what it tests.
    app.pop("scheme")
    built = ["HEXMobile", *EXTENSIONS] + (["HEXMobileTests"] if kind == "simulator" else [])
    spec["schemes"] = {"HEXMobile": {
        "build": {"targets": {name: "all" for name in built}},
        "run": {"config": "Debug", "executable": "HEXMobile"},
    }}
    pathlib.Path("project-linux.yml").write_text(yaml.safe_dump(spec, sort_keys=False))


def assemble(app, kind):
    app = pathlib.Path(app)
    products = pathlib.Path("xtool/.xtool-tmp/DerivedData/Products") / PRODUCTS[kind]
    for name in EXTENSIONS:
        shutil.copytree(products / f"{name}.appex", app / "PlugIns" / f"{name}.appex", symlinks=True)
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


def shards():
    """The classes each shard runs. The last is empty: it runs those the others don't."""
    lines = (pathlib.Path(__file__).parent / "frostline-shards.txt").read_text().splitlines()
    named = [line.split() for line in lines if line.strip() and not line.startswith("#")]
    sources = "".join(path.read_text() for path in pathlib.Path("HEXMobileTests").glob("*.swift"))
    classes = [name for shard in named for name in shard]
    for name in classes:
        if f"class {name}:" not in sources:
            sys.exit(f"frostline-shards.txt: there is no test class {name}")
        if classes.count(name) > 1:
            sys.exit(f"frostline-shards.txt: {name} is there twice")
    return [*named, []]


def xctestrun(path, shard):
    # Frostline ignores Xcode's own form of a test's name, which has no module.
    module = "HEXMobileTests"
    split = shards()
    number, _, count = shard.partition("/")
    if count != str(len(split)) or number not in map(str, range(1, len(split) + 1)):
        sys.exit(f"linux-app.py: no shard {shard}: frostline-shards.txt makes {len(split)}")
    only = split[int(number) - 1]
    skipped = [*skips(), *([] if only else sum(split, []))]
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
        "SkipTestIdentifiers": [f"{module}.{test}" for test in skipped],
        "TestingEnvironmentVariables": {
            "DYLD_FRAMEWORK_PATH": f"{products}:{frameworks}/Library/Frameworks",
            "DYLD_LIBRARY_PATH": f"{products}:{frameworks}/usr/lib",
            "DYLD_INSERT_LIBRARIES": "__TESTHOST__/Frameworks/libXCTestBundleInject.dylib",
            "XCInjectBundleInto": "unused",
        },
    }
    if only:
        target["OnlyTestIdentifiers"] = [f"{module}.{name}" for name in only]
    pathlib.Path(path).write_bytes(plistlib.dumps({
        "HEXMobileTests": target,
        "__xctestrun_metadata__": {"FormatVersion": 1},
    }))


if __name__ == "__main__":
    commands = {"project": project, "assemble": assemble, "xctestrun": xctestrun}
    if len(sys.argv) < 3 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    commands[sys.argv[1]](*sys.argv[2:])
