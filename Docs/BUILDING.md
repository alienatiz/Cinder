# Building and checking Cinder

Run commands from the project root, or open `Package.swift` in Xcode.
The development workflow requires a macOS 27.0 or later host on Apple Silicon, Xcode 27.x,
the macOS 27 SDK, and a Swift 6.x compiler at version 6.4 or later.
The app deployment target is **macOS 14.0 or later, arm64**. Build-host requirements
are separate from the app's minimum OS. Keep a single codebase;
guard APIs introduced after macOS 14 with an appropriate fallback when needed.
Builds on macOS 27 do not establish runtime compatibility with earlier versions.

For staging, prioritize physical playback, menu/window behavior, settings, and
sleep/wake checks on macOS 14 and the latest target OS. Check launch and core
playback on intermediate target versions (currently 15 and 26) before claiming
support. Use each major version's latest available patch for validation. Keep
the [runtime evidence](../ROADMAP.md#compatibility-and-limits) separate from deployment metadata.

## Compiler, language mode, and app channel

| Setting | Current value | Meaning |
|---|---|---|
| Swift compiler | 6.4 | The tool that checks sources and produces executables |
| Swift language mode | 5 by default; separate check in 6 | Language and concurrency rules applied by the compiler |
| Cinder version and channel | [Current source](../ROADMAP.md) | The app's version and distribution stage |

The project already uses the Swift 6.4 compiler. The default is Swift 5 language
mode with complete concurrency diagnostics. `Check-Xcode.command swift6` checks
Swift 6 language mode using the same compiler. Dev/Stable channel selection does
not change either setting. See the [Swift compatibility guide](https://docs.swift.org/latest/documentation/the-swift-programming-language/compatibility/).

## Prepare and build

```bash
bash Setup-Mac.command
bash Check-Xcode.command
bash Build-App.command
```

Build-App runs `python3 Tools/Validate-Source.py --sync-docs` before compiling.
The DMG and PKG scripts use the same step. Check the resulting diff and
[review feedback and release notes](RELEASING.md#public-change-history)
before pushing a distribution build.

Setup checks the host, versions, and resources, then resolves the pinned Yams
and Sparkle dependencies. Build-App embeds Sparkle and its license in the app.
Use `bash Setup-Mac.command --check-only` to inspect the environment
without downloading dependencies. Check-Xcode builds and runs XCTest in the
default language mode. Build-App runs tests and produces a release-configuration
app at `dist/Cinder (Beta).app`; this configuration does not make it a stable release.

Scripts respect the selected Xcode installation. Set `DEVELOPER_DIR` for a command
to use another installation; the global Xcode selection is not changed.
Keep `Package.resolved` in source control and exclude build caches.

```bash
# Check Swift 6 language mode separately.
bash Check-Xcode.command swift6
# Test, build, and create local installer packages.
bash Build-DMG.command
bash Build-PKG.command app
# Build a separate Terminal-only installer.
bash Build-PKG.command cli
```

For a local test DMG, `bash Setup-Mac.command` followed by
`bash Build-DMG.command` is sufficient: the latter already runs default-mode
tests and builds the app. The current output is
`dist/Cinder-<version>-arm64.dmg` with a `.dmg.sha256` checksum file. The DMG
contains the app, an Applications shortcut, and a standalone installation guide.
Building it does not change the app version, create a branch, or publish a release.
The [release guide](RELEASING.md#build-the-current-development-version) covers
manual GitHub Actions builds and optional test release drafts.

Logs are stored in `.build/mac-setup/`, `.build/compatibility-native/`,
`.build/compatibility-swift6/`, and `.build/golden-gate-app/`.
Review compiler warnings as well as exit status. Current packages use local
ad-hoc signing. Test packages can be shared without a Developer ID, but macOS may
require an explicit first-launch exception; see [installation instructions](INSTALLING.md).
Developer ID signing, notarization, and installation checks remain requirements
for Cinder's stable release.

## Terminal-only build

Choose one local Apple Silicon installer. Neither command installs anything.

| Command | Package in `dist/` | Launch |
|---|---|---|
| `bash Build-PKG.command app` (default) | `Cinder-v<version>-personal.pkg` | App with built-in CLI and optional per-user command registration |
| `bash Build-PKG.command cli` | `Cinder-CLI-v<version>-arm64.pkg` | Interactive prompt without an app installation |

The CLI package uses `.build/cli-preview/` for its tests and release build.
The `CINDER_CLI_ONLY` compilation condition removes the app entry point,
window handoff and Sparkle installer. The executable shares the app’s audio
engine, preferences, history and resources. Keep `Cinder_CinderApp.bundle`
beside the executable. The CLI package adds its directory through a dedicated
`/etc/paths.d` entry. Both local PKGs are unsigned and intended for testing.

## Intel Beta package

Cinder 1.1.0's official release target remains macOS 14 or later on Apple Silicon.
Run this command on the beta channel to build the Intel Beta disk image.

```bash
bash Build-DMG.command intel-experimental
```

This builds the same sources for `x86_64`, runs the tests through Rosetta on the
Apple Silicon build host, and packages an ad-hoc signed app. Rosetta must already
be available on the build host. Physical Intel Macs do not need Rosetta to use it.
The Intel path builds the XCTest bundles and invokes the universal XCTest runner
with `arch -x86_64`; Xcode 27's SwiftPM test helper is arm64-only. The current test
suite uses XCTest, not Swift Testing.
The Intel package is available only for beta versions.
Use `bash Build-App.command intel-experimental` to build only the app.

Outputs are kept in `dist/intel-experimental/`, including
`Cinder-<version>-x86_64.dmg` and its SHA-256 file. They do not replace
the arm64 outputs. Logs use `.build/golden-gate-app-intel-experimental/`.
The DMG contains the [Intel installation guide](INSTALLING-INTEL.md).

Intel Beta targets **macOS 14–26**. Testing uses Rosetta on Apple Silicon only.
The last Intel beta moves to Legacy at the public release of macOS 28.
For GitHub builds on `beta`, select **Include Intel Beta build**. The
[release guide](RELEASING.md#intel-beta-and-legacy) explains the transition.

The default GitHub build and the PKG command remain arm64-only.

### Checking the Intel app under Rosetta

On Apple Silicon, check the original package's signature and checksum without
opening it. Use the same private launcher for every GUI and CLI command,
including the first version check. From a native terminal, run the following
with an existing Intel beta in `dist/intel-experimental/`.

```bash
test_cinder="$(python3 Tools/rosetta_test.py)"
printf '%s\n' "$test_cinder"
"$test_cinder" --version
"$test_cinder" ui quick
```

For an extracted Actions archive, pass the path to its Intel `Cinder (Beta).app`
as the script's argument. To check the GUI session from another terminal,
run the printed path in quotes followed by `status`.
Each preparation creates a private home under `.build/`
and signs a copy named **Cinder (Rosetta Test)** with the bundle identifier
`local.chu.cinder.rosetta-test`. macOS may still show a Rosetta warning.

The copy uses separate settings, history and CLI session files. Update
installation is disabled on the copy. Use the untouched original for package
and update verification. Never distribute the test copy.

## Project layout

| Path | Contents |
|---|---|
| Sources/ | App, Core, Audio, DSP, Platform, and Storage modules |
| Tests/ | XCTest, audio fixtures, and release policy checks |
| Tools/ | Source validation, packaging, and optional music generation |
| Examples/ · ReferenceProfiles/ | Example settings and hardware reference data |
| Docs/ | Architecture, music, tooling, and release guides |
| Docs/Locales/ | Korean and Japanese README translations |

The seven FLAC tracks and test fixtures are included. Normal builds do not need a
synthesizer or instrument bank. See the [architecture guide](ARCHITECTURE.md) for
module boundaries and real-time audio constraints.

## Source checks and packaging

These checks require only Python 3 and its standard library:

```bash
python3 Tools/Validate-Source.py
python3 -m unittest discover -s Tests/Tooling -v
python3 Tools/Package-Source.py
```

CI also runs `python3 Tools/Check-Release.py` against the pull request's target
branch. For local use, this policy check expects a committed `dev`, `beta` or `main`
checkout; it rejects arbitrary feature branch names. Run the source checks and
relevant tests on your feature branch, then let PR CI validate its target.

Source checks do not replace native compilation or listening tests.
Package-Source writes a development
source ZIP under `Cinder-artifacts` beside the project; use `--output` to choose
another directory outside the source tree. The archive has a `Cinder/` root and
a checksum. Caches, build products, and private working records are excluded.

## App icon

Open `Assets/Cinder.icon` in Icon Composer to edit the flame and waveform.
`Build-App.command` uses Xcode’s asset compiler to create the layered icon
and the `.icns` fallback from the same SVG layers for both build variants.

## Optional SDK checks

Run `bash Check-LiveActivities.command` to check whether the selected macOS
SDK supports ActivityKit's lifecycle APIs and WidgetKit's `ActivityConfiguration`.
The macOS 27 SDK accepted both imports but marked those APIs unavailable.
The probe runs outside the app targets and writes logs to
`.build/live-activities-sdk/check.*/`.

Use `bash Check-LiveActivities.command --require-supported` before integrating
Live Activities. Exit code 0 means the APIs compiled, 2 means the SDK marks
them unavailable and 1 indicates a probe error. Permissions and presentation
still require runtime tests.

## Documentation and contribution

Write default guides in English. Maintain the product introduction and basic
usage instructions in [English](../README.md), [Korean](Locales/README.ko.md), and
[Japanese](Locales/README.ja.md), preserving equivalent features, limits, and
release status. Use relative links so navigation also works in source archives.

For submitting changes, see [Contributing with pull requests](../DEVELOPMENT.md).
The [release guide](RELEASING.md) and [roadmap](../ROADMAP.md) describe staging and
release gates. Preserve the app ID and existing `Swinder` preferences; opening the
app or loading a preset must not start playback or activate a schedule.

## WidgetKit toolchain

Run `bash Check-Widgets.command` to compile and link an isolated Swift 6
WidgetKit extension against the selected macOS SDK. The SDK ships with Xcode.
The probe stays under `.build/` and does not register a widget, sign an app
or access a shared container.

Both native checks and app builds compile the shipping extension separately
in Swift 6. To include it in a local development app, use an Apple Development
identity from your login keychain. Specify its fingerprint if several match.

```sh
CINDER_WIDGET_SIGN_IDENTITY="Apple Development" bash Build-App.command
```

The app and its embedded extension use the same team-prefixed macOS App Group.
The default ad-hoc build omits the extension and never opens the group.
No signing account, key or team identifier belongs in source control.

Open the signed build once and add **Cinder → Burn-in session** from Edit Widgets.
The widget reads a local snapshot of the session, including the earphone and
output names. Cinder requests updates on state changes and writes a checkpoint
every five minutes during playback. The countdown uses a system timer.
macOS schedules [WidgetKit refreshes](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).
If a countdown expires without a new status, open Cinder to check playback.
