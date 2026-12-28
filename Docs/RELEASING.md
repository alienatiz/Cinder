# Development and stable releases

The current development branch is `dev`. Stable releases will use `main` and
version tags. The first stable target is 1.1.0. No stable or LTS release has shipped.

| Stage | Source | Automated result |
|---|---|---|
| Development | `dev`, see [source version](../ROADMAP.md) | Lightweight source checks; no app build |
| Staging validation | Manual run on `dev` or `main` | DMG, app ZIP, SHA-256 files, and commit identification; retained in Actions for 14 days |
| Test distribution | Manual `dev` run with **Prepare a test release draft** selected | The same files in a GitHub Release **draft**, marked as a pre-release |
| Stable preparation | `main`, for example `1.1.0` | Lightweight source checks; no app build |
| Release point | A tag such as `v1.1.0` on a commit included in `main` | A GitHub Release **draft** after a successful build |
| Change review | Pull request targeting `dev` or `main` | Lightweight source checks only |

Development commits do not each produce a Mac build or Release. Staging is a
manual validation step at a selected commit, not a branch. Do not add `latest`,
`stable`, or `beta` branches. Publish only approved versions in GitHub Releases.
Current development source is published on `dev`; create `main` when promoting
the first stable release.

## Build the current development version

Use `dev` to test the integrated application. A separate branch is not needed
just to produce a build. For an independent feature or experiment, create a
working branch from `dev`, test locally, and submit a pull request to `dev` before
using this shared build workflow. Manual CI app builds accept `dev` and `main`
only; pull requests still receive source checks.

1. Commit and push the changes to `dev` after their checks pass.
2. Open **Actions → Build → Run workflow** and select **dev**.
3. Leave **Prepare a test release draft (dev only)** unchecked for an Actions-only
   build. Check it when preparing files for a test distribution.
   On `dev`, also select **Include Intel Beta build (macOS 14-26, dev only)**
   to add Intel packages alongside Apple Silicon packages.
4. Start the workflow. Confirm its commit matches the intended source, and wait
   for source checks and the macOS job to pass.
5. Download `Cinder-staging-1.0.0-dev-<commit>-arm64` from the run's **Artifacts**.
   Unzip the artifact container to find the DMG, app ZIP, checksums, and build details.

The branch choice selects its current commit when the run is dispatched; later
commits do not change that run's source. Check the displayed commit before using
its result. For repeat testing of an earlier run, choose **Re-run all jobs** on
that run. It uses the original commit. Workflow changes made later will not be
part of that rerun.

If GitHub CLI is installed and authenticated with repository write access:

```bash
# Build files only.
gh workflow run build.yml --repo alienatiz/Cinder --ref dev
# Also prepare a test release draft.
gh workflow run build.yml --repo alienatiz/Cinder --ref dev -f test_release=true
# Prepare one test draft containing Apple Silicon and Intel Beta files.
gh workflow run build.yml --repo alienatiz/Cinder --ref dev -f test_release=true -f intel_experimental=true
```

Use only the public version and `CFBundleVersion` in every GitHub release title,
for example `1.0.0-dev (5.5.0)`. Put feature names in the body. Keep tag names
unchanged so existing download and update links continue to work.

Increment `BUILD_VERSION` and `Identity.build` together before
preparing a new test distribution. Keep one changelog per public version.
Before requesting a test draft, replace the contents of [PRERELEASE.md](PRERELEASE.md)
with the changes since the last public test. Match the title to the build and
set `Previous commit` to the last distributed revision. In English, Korean and
Japanese, lead with the main change and any action needed to upgrade. Group
changes by task. Give the exact control or menu path, the old symptom and what
users should see now. Include a short example when timing or limits change.

`Tools/Prerelease.py` checks the title and translations, then adds package links,
installation steps, signing and hardware limits, feedback links and a comparison
with the previous test. Check the date and links before publishing.
Changes to the draft template do not modify published releases.

The tag uses the base version, branch, bundle build and seven-character commit hash.
For example, `test-1.0.0-dev-5.3.0-abcdef0` targets the full commit used for the
packages. The app retains its public version on the `dev` channel. The footer links to the source commit and test logs.

New runs and reruns of the same commit use the same tag. If its release already
exists for that full commit and contains all requested asset filenames, the job
keeps the original notes and assets and skips creation. Missing files stop the job;
this also catches requesting Intel after an arm64-only draft already exists.
Inspect an incomplete draft manually before sharing it; a rerun does not replace
partial uploads or append files. An existing tag without a release, or a release
for a different target, stops creation for review. Existing tags and releases are
not moved or overwritten. The `test-` prefix does not trigger the stable `v*`
workflow. Earlier tags keep their original names and links.

A draft is not publicly downloadable. Review the assets and notes under
**Releases**, keep **Set as a pre-release** enabled, then publish the draft when
ready to share it. It is not designated as the latest stable release. Public
test downloads can then use the Release assets without relying on expiring
Actions artifacts. No draft or release is created when the option is unchecked.

Test builds currently use ad-hoc signing and are not notarized. See
[Installing Cinder](INSTALLING.md) for the first-launch steps and current testing
limits. Publishing a test pre-release does not satisfy the stable release gates.
For a local DMG without GitHub Actions, run `bash Build-DMG.command`; see the
[build guide](BUILDING.md).

### Intel Beta and Legacy

Stable releases target Apple Silicon. Intel Beta targets macOS 14–26 and stays
on the development channel. Tests run through Rosetta on Apple Silicon. Physical
Intel Mac compatibility remains unverified.

For an Intel Beta draft, select both manual options on `dev`. Selecting only
the Intel option keeps both packages in Actions. Automatic runs, `main` and
stable tags exclude Intel. A failed Intel build or test blocks the combined draft.
The workflow input `intel_experimental`, local command
[`bash Build-DMG.command intel-experimental`](BUILDING.md#intel-beta-package)
and filename suffix `x86_64-experimental` stay unchanged. Existing installations
look for that exact suffix when downloading updates.

#### Transition at the public release of macOS 28

1. Confirm general availability in [Apple’s macOS version list](https://support.apple.com/en-us/109033).
   A preview, release candidate, SDK or build host version does not trigger the change.
2. Identify the latest published Intel Beta with a complete set of downloads and
   matching checksums. Link to that build as **Intel Legacy** from the installation
   guide and all three READMEs. Preserve the published tag, files and checksums.
3. Retire routine Intel Beta packaging from the release workflow. Keep the last
   compatible download available for macOS 14–26. Move new development builds
   forward on Apple Silicon. Leave existing installations and settings intact.

## Sign in-app updates before publishing

Use the signing Mac at the exact release commit. Run `bash Build-App.command` to
resolve the pinned Sparkle tools. Keep the private key for the
`local.chu.cinder.updates` account in the signing Mac's login keychain. Store
a protected backup separately. Only the public key belongs in the repository.

1. Check the draft target and Actions run. Download each reviewed app ZIP and
   its matching `.zip.sha256` into a new folder. Compare the digests with the
   trusted build artifacts before signing.
2. Run `python3 Tools/Sign-Updates.py /path/to/reviewed/*.zip`. The tool checks
   the archive name, checksum, app metadata and key against the checkout. It
   signs the ZIP and verifies both signatures locally.
3. Attach each resulting `.xml` to the matching draft alongside its unchanged ZIP.
   Check the printed tag, filenames and architecture. Changing a signed file
   requires signing it again. Keep the DMG and its checksum for manual installs.

Increase `CFBundleVersion` for every update, including the first stable build.
The feed names match the ZIP stems. Each signed feed targets one architecture
and release. A Sparkle signature does not provide Apple notarization.

## Channel selection in the app

Choose `dev` or `stable` in Settings → Updates. The choice is saved in
`swift-updates-v1.json` in the existing settings directory without modifying
playback or UI settings files. Existing installations without this file default
to the installed app's channel: `stable` for stable builds and `dev` for development
and validation builds.

At launch Cinder checks public GitHub Releases once. **Later** keeps the offer
in Settings without downloading the package. Changing channels or selecting
**Check for Updates** refreshes the result. Development
uses published `test-X.Y.Z-dev-<build>-<sha>` pre-releases. Stable uses only published
`vX.Y.Z` releases. Drafts and Actions artifacts are excluded. For development
releases sharing a public version, the app compares bundle builds numerically
and excludes its own revision. Older tags without a build use the source commit
timestamp. A stable release takes precedence over the same
development version. A channel change never installs or restarts the app.

**Download DMG** requests the matching release asset only on demand. Cinder checks
the byte count and GitHub's SHA-256 digest before saving it to Downloads. A missing
digest or a mismatch stops the transfer. **Show in Finder** reveals the saved file.
**Install Now** is available for a matching ZIP and signed feed on standard
builds. Sparkle verifies both signatures before extracting the app. Widget
builds keep manual installation to avoid silently losing the extension.
Playback, output checks and pending schedules block installation. Installing
locks playback until Cinder reopens or the update ends.

## Automation

The repository uses one workflow, `.github/workflows/build.yml`. Pushes and pull
requests run only step 1 below. When enough work is ready, choose `dev` under
Actions → Build → Run workflow to start staging validation. Commit count does not
trigger it. Stable version tags also trigger app builds. There is no always-on
server or scheduled build.

Source checks and release draft jobs use `ubuntu-24.04` explicitly so a change to
`ubuntu-latest` does not switch their OS version. GitHub still updates packages
within that image. The app itself is built on the `xcode-27` macOS runner.

1. Check metadata, translations, music hashes, Bash syntax, and branch/tag policy.
2. Prepare dependencies on GitHub's `xcode-27` arm64 runner.
3. Run the separate Swift 6 check, default-mode XCTest, and release-configuration app build.
4. Create and verify a DMG; store it alongside an app ZIP preserving executable permissions, checksums, and build identification in Actions.
   When requested on `dev`, repeat the default-mode tests and packaging for Intel Beta.
5. Create a Release draft for a stable version tag, or a pre-release draft when explicitly requested on `dev`. Never publish either automatically.

New push/PR checks cancel older checks of the same event kind and branch. A manual
or tag build already in progress is allowed to finish. Logs are
retained for 7 days and app artifacts for 14 days; neither build products nor local
working records belong in the repository. Staging filenames include the version
and short commit hash to distinguish builds. The development app displays
`Cinder (Dev)` and the public version from `VERSION`.

GitHub's `xcode-27` runner was in **public preview** when checked on 2026-09-24.
The workflow verifies the actual OS, Xcode, SDK, and Swift and fails on a mismatch.
An image name does not establish real-device compatibility. Check availability
and run results in Actions. See the [runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
and [Xcode 27 image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md).

## Public change history

Keep one entry per public version in the [release notes](../RELEASE-NOTES.md)
and the app’s `changelog.json`. Update the relevant topic when a feature changes.
Keep the app summary to one screen in English, Korean and Japanese. Run the
changelog layout test for all three languages. Put additional detail in the
release notes. For the first stable release, finalize the development entry as
`1.1.0` without listing the same changes again. Preserve prior stable entries for later versions.

Before each version build, review feedback and prepare the documents in this order.

1. Compare changes since the last distributed commit with incoming reports.
   Record the reproducible symptom, release priority and next check in
   [Feedback and next checks](../ROADMAP.md#feedback-and-next-checks). Link
   [evidence](../VALIDATION.md) before closing an item. Keep device listening
   and long-session checks open until tested. Exclude private paths and logs.
2. Review the release notes and all three in-app summaries against the selected
   commit. Update the three READMEs for changes in setup or playback. Update the
   [glossary](../GLOSSARY.md) when product terms change and record significant
   trade-offs in [architecture decisions](adr/).
3. Run `python3 Tools/Validate-Source.py --sync-docs` and review the diff.
   Local app builds also run this step. It synchronizes the current version
   in the three READMEs, the current release heading and the source identity in
   the roadmap. It leaves release copy, feedback and test results to the reviewer.
   Commit those updates with the release preparation before dispatching Actions.
4. GitHub checks the committed documents without editing them. A stale label,
   missing translation or mismatched changelog stops the build before packaging.
   Confirm that the draft describes the packages and links to the right commit.

Use the public version in release copy. Include the internal build in the GitHub
release title, source identity and validation records. Keep one change history
per public version.

## Promoting a version

Keep the published `1.0.0-dev` packages intact. Prepare the next development
series as `1.1.0-dev`. Staging artifacts use the commit hash. If separate validation
stages become necessary, versions such as `1.1.0-beta.1` or `1.1.0-rc.1` can be
introduced deliberately. `dev` accepts prerelease versions only; `main` accepts
stable versions such as `1.1.0` only.

For release preparation, update these together and run the source checks:

- `VERSION`
- `Build-Identity.sh`: public, marketing, and build versions; channel; app name
- `Sources/CinderCore/Models.swift`: Identity version, build, and channel
- `Sources/CinderApp/Resources/changelog.json`: actual changes for the version

Stable builds use channel `stable` and name `Cinder`. Current development builds
use channel `dev` and name `Cinder (Dev)`. Future alpha/beta/rc builds use their
respective channels and `Cinder (Beta)`. Increase the internal build number for
each new distribution. Preserve `local.chu.cinder` and the existing `Swinder`
settings location. Channels currently share settings; separate installations and
isolated settings are not supported.

Promote source that satisfies [ROADMAP.md](../ROADMAP.md) to `main`, then tag the
release commit with `v` followed by the exact VERSION value. Do not move or
overwrite tags. Release checks reject invalid tags, development version tags,
and commits that are not included in `main`.

Automated builds currently use ad-hoc signing. Review device results and release
notes, then prepare Developer ID signed and notarized files before publishing.
The [release body](RELEASE-DRAFT.md) begins with an introduction to Cinder as an
audio burn-in app. Check the description against that version's actual features,
explain how to install and upgrade, and list known limitations and feedback links.
For later releases, lead with the most important changes since the previous stable
version and group the details by task. Verify device playback, scheduling, upgrades,
long sessions and the seven built-in tracks against the roadmap before publication.
Replace the ad hoc packages with reviewed distribution packages.

## When to add LTS

LTS is a commitment to provide bug and security fixes for an older version after
new versions are released. Cinder does not designate an LTS before its first stable
release. If new features or OS requirements later leave users on an older version,
define its support end date and maintenance scope before adding a branch such as
`release/1.x`. Explicitly extend CI branch and tag-origin rules at that point;
current CI does not accept that branch.

## Collaboration

Every ChatGPT/Codex commit records Byeongcheol Kim's author identity and
`Co-Authored-By: OpenAI <noreply@openai.com>`.
