#!/usr/bin/env python3
"""The Swift packages the app uses, built once and kept in linux/packages/<device|simulator>, so a
build compiles only the app. CI caches that folder by its key. Caches here are public, so it holds
only what was compiled from the packages' own source, and nothing of Apple's SDK. Run from ios/, by
linux-build.sh.

linux-packages.py key <device|simulator>: prints a hash of all that decides what gets built.
linux-packages.py project <device|simulator> <folder>: writes a project there that uses the packages
  and has nothing else in it.
linux-packages.py collect <device|simulator> <folder>: keeps what that project's build made of them.
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys

PRODUCTS = {"device": "Release-iphoneos", "simulator": "Debug-iphonesimulator"}


def used():
    """The parts of project.yml that decide how the packages are built."""
    import yaml

    spec = yaml.safe_load(pathlib.Path("project.yml").read_text())
    dependencies = {
        json.dumps(each, sort_keys=True)
        for target in spec["targets"].values() for each in target.get("dependencies", []) if "package" in each
    }
    return {
        "options": spec["options"], "packages": spec["packages"],
        "dependencies": [json.loads(each) for each in sorted(dependencies)],
    }


def key(kind):
    digest = hashlib.sha256(json.dumps([kind, used()], sort_keys=True).encode())
    # The actions name the versions of Swift, xtool and the SDK.
    actions = [f"../.github/actions/{name}/action.yml" for name in ("ios-linux", "xcode-sdk")]
    for path in (__file__, "Package.resolved", *actions):
        digest.update(hashlib.sha256(pathlib.Path(path).read_bytes()).digest())
    print(digest.hexdigest())


def project(kind, folder):
    import yaml

    folder = pathlib.Path(folder)
    folder.mkdir(parents=True)
    (folder / "main.swift").write_text("")
    spec = used()
    (folder / "project.yml").write_text(yaml.safe_dump({
        "name": "Packages",
        "options": spec["options"],
        "packages": spec["packages"],
        "targets": {"Packages": {
            "type": "application",
            "platform": "iOS",
            "sources": ["main.swift"],
            "dependencies": spec["dependencies"],
            "settings": {"base": {"GENERATE_INFOPLIST_FILE": "YES", "SWIFT_VERSION": "6.0"}},
        }},
        "schemes": {"Packages": {"build": {"targets": {"Packages": "all"}}}},
    }))
    (folder / "xtool.yml").write_text("version: 1\nscheme: Packages\nskipLSP: true\n")


def collect(kind, folder):
    built = pathlib.Path(folder) / "xtool/.xtool-tmp/DerivedData"
    products = built / "Products" / PRODUCTS[kind]
    if bundles := [path.name for path in products.glob("*.bundle")]:
        sys.exit(f"linux-packages.py: {', '.join(bundles)}: a package with resources needs them put in the app")
    kept = pathlib.Path("linux/packages") / kind
    making = kept.with_name(f"{kind}.new")
    shutil.rmtree(making, ignore_errors=True)
    making.mkdir(parents=True)
    for module in products.glob("*.swiftmodule"):
        if module.stem != "Packages":
            shutil.copytree(module, making / "modules" / module.name)
    for target in (built / "Intermediates.noindex").glob(f"*.build/{PRODUCTS[kind]}/*.build"):
        objects = sorted(map(str, target.glob("Objects-normal/arm64/*.o")))
        name = target.stem.removesuffix("-t")
        if objects and target.parts[-3] != "Packages.build":
            subprocess.run(["llvm-ar", "--format=darwin", "rcsD", str(making / f"lib{name}.a"), *objects], check=True)
            # A C target's module is its headers.
            for headers in (built / "SourcePackages/checkouts").glob(f"*/Sources/{name}/include"):
                shutil.copytree(headers, making / "include" / name)
    if not list(making.glob("*.a")):
        sys.exit("linux-packages.py: found nothing the packages were built into")
    shutil.rmtree(kept, ignore_errors=True)
    making.rename(kept)


if __name__ == "__main__":
    commands = {"key": (key, 1), "project": (project, 2), "collect": (collect, 2)}
    command, arguments = commands.get(sys.argv[1] if len(sys.argv) > 1 else "", (None, 0))
    if not command or len(sys.argv) != 2 + arguments or sys.argv[2] not in PRODUCTS:
        sys.exit(__doc__)
    command(*sys.argv[2:])
