# Internal TestFlight releases

Part of [Hex for iPhone](../README.md).

How Hordex reaches TestFlight, then how Hex does.

## Hordex

Every merge to `dev` that changes the iPhone app uploads a build to
[Hordex's TestFlight](https://appstoreconnect.apple.com/apps/6852012601/testflight/ios), where the
internal group **Testers** gets it by itself. The **iPhone app** workflow
(`.github/workflows/ios.yml`) does it all on Linux:

- On a pull request, `build` compiles the app, keyboard and widgets with
  [xtool](https://github.com/eli0shin/xtool) (`scripts/linux-build.sh`). `test-app` builds them for the
  simulator, and four `test` machines each run a share of the unit tests (`scripts/linux-test.sh`) in
  [Frostline](https://github.com/Crowd-Volt/frostline), Apple's iOS 26.5 simulator on Linux.
- On `dev`, `build` takes the app a pull request built from exactly the same files, and builds only when
  there is none. When all of that pull request's run passed, the upload starts at once. Otherwise it
  waits for `test`, which runs again either way.
- `ios-testflight.yml` signs the app (`scripts/sign-ipa.py`), uploads it and asks Apple what became of
  it (`scripts/testflight-upload.py`). It fails when Apple rejects the build.

What to know:

- **Build number:** the commit's time, UTC, so builds sort in the order their commits merged. Once a
  newer commit's build is up, an older commit's job uploads nothing. That also happens when two merges
  land close together and the later one is ready first; its build has both. The version stays at
  `MARKETING_VERSION`.
- **The same build again:** TestFlight's builds expire after 90 days. To upload `dev` again, start the
  **iPhone app** workflow on `dev`; the number gets `.1`, `.2` and so on. It takes no inputs and needs
  nothing left from earlier runs: once the app a pull request built is gone, it builds and tests it
  again. A run started this way fails when it uploads nothing. Through GitHub's API it is
  `POST /repos/eli0shin/hordex/actions/workflows/ios.yml/dispatches` with `{"ref": "dev"}`, and the
  token needs this repository's **Actions** permission, read and write.
- **Internal only:** builds are marked for internal testing, so they can't go to external testers or
  the App Store.
- **Parts made on a Mac:** `mac-made/` holds what only Apple's tools can make: the compiled shader, the
  icon and images, and the App Intents and Siri data. The `check` job fails when something they are made
  from has changed. `scripts/mac-made.sh` remakes them on a Mac; commit the result.
- **The app travels sealed:** artifacts are public and the app has pieces of Apple's SDK in it, so
  `scripts/sealed-app.py` encrypts it with a key made from `XCODE_SDK_DEPLOY_KEY`. It opens only for the
  files it was built from, and is kept for 14 days. The simulator's app goes from `test-app` to `test`
  the same way and is kept for one; after that, re-run all jobs, not only the failed ones.
- **Swift packages** are built once per version (`scripts/linux-packages.py`) and cached, for every
  branch once `dev` has them. A package that brings resources needs them put in the app by hand; the
  build says so.
- **Xcode's SDK** comes from the private `eli0shin/xcode-sdk` with a read-only deploy key, the
  `XCODE_SDK_DEPLOY_KEY` repository secret. Hordex is public, so nothing from there may reach a cache, an
  artifact or a log. GitHub gives pull requests from forks no secrets, so they run `check` alone.
- **A new Xcode:** put its files in `eli0shin/xcode-sdk` (its README says how), then set `XCODE_SDK` in
  `.github/actions/xcode-sdk/action.yml` and `SWIFT` in `.github/actions/ios-linux/action.yml`, and run `scripts/mac-made.sh`.
- **Skipped tests:** `scripts/frostline-skips.txt` names the tests that can't pass in Frostline and why.
  `xcodebuild test` on a Mac runs them all.
- **Which machine runs which tests:** `scripts/frostline-shards.txt`. A new test class needs no line there.
- **Signing secrets** are in the `signed-release` environment, which only `dev` can deploy to: the App
  Store Connect API key, the Apple Distribution certificate, and an App Store profile each for the
  app, keyboard and widgets. The certificate and profiles expire on 2027-12-24. A new capability on
  a target needs a new profile for it, and a new extension also a line in `scripts/sign-ipa.py`.
- **Crash reports** from these builds don't name functions: xtool makes no symbol files.

To upload from a Mac with Xcode instead, with the same secrets in the environment:

```sh
ios/ci_scripts/ci_post_clone.sh
ios/scripts/testflight-ipa.sh /tmp/hordex "$(ios/scripts/testflight-upload.py --build-number)"
ios/scripts/testflight-upload.py --wait "$(ios/scripts/testflight-upload.py /tmp/hordex/HEX.ipa)"
```

## Hex

None of this runs for Hordex; it is Hex's own release process.

[Hex Mobile in App Store Connect](https://appstoreconnect.apple.com/apps/6836837368/testflight/ios)
uses Anomaly's signing team. The GitHub **Release Hex Mobile** workflow checks
`dev` at noon and 6 p.m. Chicago time, or on manual dispatch, and cuts an
`ios-beta-*` prerelease when iOS inputs have changed. These tags are separate
from desktop releases. The marketing version stays fixed across beta builds.
`MARKETING_VERSION` stays 9.0.0 for TestFlight, so every `dev` build reaches testers
without a new beta review; it's never submitted to the App Store. App Store releases are
1.0.x and use their own version. Apple rejects any upload below the highest approved App
Store version, so TestFlight's version must stay above every App Store release. To build one, run `scripts/marketing-release.sh <version> [commit]`, which pushes
the tag `ios-beta-appstore-<version>` (e.g. `ios-beta-appstore-1.0.0`) on that `dev` commit:
it matches the Xcode Cloud start condition, and `ci_scripts/ci_post_clone.sh` stamps that
version into `project.yml` before generating the project. Once Apple approves a
version, later uploads must be higher than it. Hex Mobile is iPhone only (`TARGETED_DEVICE_FAMILY` 1).
An iPad still installs it (as an iPhone app) and runs its keyboard as an iPad keyboard: the full
keyboard or the dictation bar, as Settings › Keyboard chooses (see **iPad** under the full
keyboard; until build 117 an iPad always showed the bar). Docked, the bar keeps its top 44 pt clear:
iPadOS adds its shortcut bar (undo, redo, paste) to a custom keyboard, usually above it but
in some apps over its top (Notes, iPadOS 26.6), where it covered the bar's top row. A
floating keyboard (iPhone-wide) has no shortcut bar and no strip. The bar's top row is
40 pt tall around its 26 pt pills, and every control in it takes taps across the row's
full height, at least 44 pt wide, with the Hex mark and each tray's close reaching the
screen's edges.

The Xcode Cloud workflow needs a tag start condition with prefix `ios-beta-`,
container `ios/HEXMobile.xcodeproj` (generated by `xcodegen`), shared scheme `HEXMobile`, an iOS Archive
action, and a TestFlight post-action for **Hex Internal**. Cloud owns the build
number. Verify the run's source tag and the processed build in that group.
