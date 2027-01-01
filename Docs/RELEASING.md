# Development and stable releases

The current development branch is `dev`. Stable releases will use `main` and
version tags. The next public release is **1.1.0** for Apple Silicon.

| Stage | Source | Automated result |
|---|---|---|
| Development | `dev`, see [source version](../ROADMAP.md) | Lightweight source checks; no app build |
| Staging validation | Manual run on `dev`, `beta` or `main` | DMG, app ZIP and checksums retained in Actions for 14 days |
| Public beta | Manual `beta` run with **Prepare a public beta draft** selected for a new major version | A prerelease draft with the packages and one `SHA256SUMS` file |
| Stable preparation | `main`, for example `1.1.0` | Lightweight source checks; no app build |
| Release point | A tag such as `1.1.0` on a commit included in `main` | A GitHub Release **draft** after a successful build |
| Change review | Pull request targeting `dev`, `beta` or `main` | Lightweight source checks only |

Use `dev` for development and pull requests. Create `main` when promoting the
first stable release. After `1.1.0`, only new major versions such as `2.0.0`
and `3.0.0` qualify for a public beta. Patch and minor updates go through
internal validation and [stable promotion](#promoting-a-version).

## When to build

Wait for at least **35 new commits** (one [GitHub history page](https://github.com/alienatiz/Cinder/commits/dev/))
before considering another app build. Set `last_build` to the commit SHA of
the last successful Actions app build in the candidate’s history. Skip source
checks, failed builds and hotfixes on separate branches when choosing that SHA.

```bash
git merge-base --is-ancestor "$last_build" HEAD &&
  git rev-list --count "$last_build..HEAD"
```

If the command prints no count, check that the selected build belongs to this
history. Keep testing each change and group related work in one commit.
At 35 or more, review the changes, feedback and test results against the
[roadmap](../ROADMAP.md). Defer the build if the candidate still needs work.

After `1.1.0` ships, an urgent patch for a crash, lost data or unsafe output
routing may bypass the commit count. Use the next patch version and review
the fix, regression tests, package and upgrade path before distribution.
The exception affects timing only. It never enables a public patch beta.

## Select a release commit

Start the [release review](#public-change-history) on `dev`. Keep a beta
version in `VERSION` on `dev` and `beta`. This identifies a test package.
Only an eligible manual run on `beta` can prepare a public prerelease.

**First stable release.** Keep `1.1.0-beta1` as the final public beta.
Use `dev` for bug fixes and regression tests. Leave the public draft option
off during internal checks. Once the [release criteria](../ROADMAP.md#implementation-and-release-validation)
are met, follow the [stable steps](#promoting-a-version) for `Prepare 1.1.0`.

**Patch and minor updates.** Test on `dev` with the draft option off.
For example, `1.1.1-beta` and `1.2.0-beta` may be used internally. Keep
`Docs/PRERELEASE.md` at the last public candidate. Prepare `1.1.1` or
`1.2.0` directly for `main` using the [stable steps](#promoting-a-version).
Skip the public beta branch and tag.

**Public betas.** Check [eligibility](#beta-numbering) first. Commit the
version, release notes and summaries on `dev` with the exact subject
`Prepare <VERSION>`, for example `Prepare 2.0.0-beta`. Fast-forward `beta`
to that reviewed commit.

```bash
git push origin dev
git push origin HEAD:refs/heads/beta
```

Dispatch the beta workflow manually on `beta`. It checks the commit subject
against `VERSION` before allocating a Mac runner. The run, release tag, assets
and notes refer to that commit even if `dev` advances. Do not create a new
branch for every beta. To revise an unpublished candidate, make the fixes on
`dev` and use `Prepare <VERSION> revision` for the new beta commit. The suffix
appears only in the commit subject. Keep the same version, tag, release title
and download names. Once a version is distributed, advance the
version for the next release.

## Build the current development version

1. Check [when to build](#when-to-build) and push the tested changes to `dev`.
   For beta distribution, run
   `git push origin <reviewed-commit>:refs/heads/beta`. Never force this update.
2. Open **Actions → Build → Run workflow**. Select **dev** for internal
   Apple Silicon validation or **beta** for a reviewed beta candidate.
3. Leave **Prepare a public beta draft** off for internal builds. Enable it
   only for an eligible public beta on **beta**.
   Drafts for `1.1.0-beta0` and `1.1.0-beta1` include both architectures.
   For other betas, select **Include Intel Beta** to add Intel packages.
4. Start the workflow. Confirm its commit matches the intended source, and wait
   for source checks and the macOS job to pass.
5. Download the artifact for your architecture, such as `Cinder-1.1.0-beta1-arm64`.
   Unzip the artifact container to find the DMG, app ZIP and checksums.

The branch choice selects its current commit when the run is dispatched; later
commits do not change that run's source. Check the displayed commit before using
its result. For repeat testing of an earlier run, choose **Re-run all jobs** on
that run. It uses the original commit. Workflow changes made later will not be
part of that rerun.

If GitHub CLI is installed and authenticated with repository write access:

```bash
# Build files only.
gh workflow run build.yml --repo alienatiz/Cinder --ref dev
# Prepare an unpublished draft for an eligible public beta.
gh workflow run build.yml --repo alienatiz/Cinder --ref beta -f test_release=true
# Prepare one test draft containing Apple Silicon and Intel Beta files.
gh workflow run build.yml --repo alienatiz/Cinder --ref beta -f test_release=true -f intel_experimental=true
```

Use the exact public version as the GitHub release title, for example
`1.1.0-beta0` or `1.1.0`. Put feature names in the body.

### Write the GitHub release post

Use [PRERELEASE.md](PRERELEASE.md) for beta drafts and
[RELEASE-DRAFT.md](RELEASE-DRAFT.md) for stable drafts. Match the selected title to
`VERSION`. Start each language with a short introduction.
Give two to four highlights in a single list. Keep setup and
compatibility details under `### Installation`. Update the three translations
in [RELEASE-FEATURES.md](RELEASE-FEATURES.md) when capabilities change.
Keep preview commands in the `### Beta` section. The stable renderer omits
those items, the Terminal guide and Intel Beta packages.

Preview either draft offline with `python3 Tools/Prerelease.py` or add
`--stable`. Supply `VERSION`, `BUILD_DATE` (`YYYY-MM-DD HH:MM UTC`),
`GITHUB_SERVER_URL`, `GH_REPO`, `GITHUB_SHA`, `GITHUB_RUN_ID` and
`ARM_ARTIFACT`. Set `TEST_TAG` and optionally `INTEL_ARTIFACT` for a beta,
or `RELEASE_TAG` equal to `VERSION` for stable. To preview the runner versions,
set `BUILD_TOOLS` to the macOS, Xcode and Swift versions. Use a checkout with full
history. The renderer prints Markdown and does not upload anything.

Set `Previous commit` to the full SHA of the last public build on this line
of development. For the first stable draft, use the last distributed beta.
For subsequent stable drafts, use the previous stable release.
Each line below the previous commit names the last commit in a topic and
the link label. Use `HEAD` for the final group. The renderer checks ancestry,
counts the commits in each range and links to the exact comparison. Use a
single group for a small fix. Never include the raw commit log in the highlights.

`Tools/Prerelease.py` uses the UTC time recorded after packaging on macOS.
**Guides and build details** lists the channel, architectures, runner versions,
app signing, source commit and test logs. Check the signing statement against
the packaged app before publishing.
It adds the available downloads, localized features, installation notes,
commit groups and guides. Keep drafts under 9,900 characters so the release
list shows every link. Review the links and the rendered text before publishing.
Existing releases are unchanged when a template changes.

When output routing changes, use the [independent output tests](../ROADMAP.md#independent-output)
to check the notes in all three languages. Distinguish changing the macOS
default from losing the selected device. If you include test results, name
the devices, rates and duration. Only describe fixes present in the release
commit. Keep the setup example in the [first stable draft](RELEASE-DRAFT.md).

After publication, verify the downloads, checksums and signed feeds for each
architecture. Add the release to [All versions](RELEASES.md) on `dev` with
its UTC publication date and verified DMG links. List available releases
in descending version order. Keep each release’s notes, source and downloads
pinned to its own revision.

## Release tags

| Distribution | Git tag | Release title |
|---|---|---|
| Last commit-based tag | `test-1.1.0-beta0-<sha>` | `1.1.0-beta0` |
| First version-only tag | `1.1.0-beta1` | `1.1.0-beta1` |
| First stable release | `1.1.0` | `1.1.0` |
| Patch | `1.1.1` | `1.1.1` |
| Minor | `1.2.0` | `1.2.0` |
| First beta of the next major version | `2.0.0-beta` | `2.0.0-beta` |

The 5.5.1 updater and the first 1.1 beta only recognize the original tag
format. Both the compatibility beta and the first short-tag beta include
Apple Silicon and Intel packages so Intel users can update across the change.
Publish `1.1.0-beta0` with both signed feeds before using short tags. Keep
its tag and files available to users who update later. Before a version-only
release, the workflow checks that the beta0 tag is on `beta` and its original
DMG, ZIP and XML files are still available for both architectures.

Before publishing each update, check the matching DMG, ZIP and signed XML
for each architecture. After publication, verify **Install Now** and relaunch
on an idle test Mac. Check the installed version in Settings and confirm
that the channel and playback preferences survived.

- On Beta, test both 5.5.1 and `1.1.0-beta` to `1.1.0-beta0`, then `1.1.0-beta0` to `1.1.0-beta1`.
- On Apple Silicon, test the switch from `1.1.0-beta1` to Stable and the update to `1.1.0`.
  Also test a manual installation of the stable DMG over beta0.
- Keep Intel on Beta. Confirm that Stable offers no Apple Silicon package to Intel users.

Keep signed URLs unchanged. Do not add tag aliases. Internal builds stay
in Actions. Each public version identifies one distribution. Use a new
version for a different public package.

New beta runs and reruns of the same commit use the same tag. If its release already
exists for that full commit and contains all requested asset filenames, the job
keeps the original notes and assets and skips creation. Missing files stop the job;
this also catches requesting Intel after an arm64-only draft already exists.
Inspect an incomplete draft manually before sharing it; a rerun does not replace
partial uploads or append files. An existing tag without a release, or a release
for a different target, stops creation for review. Existing tags and releases are
not moved or overwritten. Only `X.Y.Z` tags trigger stable builds.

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

### Download names and beta0 updates

From `1.1.0-beta1`, link only `Cinder-<version>-<architecture>.dmg` and
the matching ZIP in **Downloads** and [All versions](RELEASES.md).
Use `arm64` for Apple Silicon and `x86_64` for Intel Beta.

Both draft jobs verify the original Actions checksums, then stage the
DMGs, ZIPs and one `SHA256SUMS` file in a clean directory. Each published
package name has its own entry, including the beta1 compatibility copies.
The individual `.sha256` files stay in Actions. To verify all packages,
download them and the manifest into one folder and run
`shasum -a 256 -c SHA256SUMS` there. The signed XML feeds are added later
and verified by Sparkle. If rolling back this format, revert publication
before removing manifest support from the signing tool.

Only `1.1.0-beta1` includes a second copy of each verified DMG and ZIP
under the names beta0 expects. Each ZIP URL needs its own signed XML feed.
For `1.1.0` and later releases, including future major betas,
check **Assets** for one DMG, one ZIP and one signed XML per architecture.

Beta0 checks only the newest release on its channel. While beta1 is the
latest public beta, beta0 can update to it in the app. When a newer beta
replaces it, direct users still on beta0 to the latest
[DMG for their Mac](INSTALLING.md#updating-a-beta).

The workflow depends on the filename and signing tools. If you revert the
change, revert the workflow and draft links first, then the tools, then the
app lookup. Preserve all published files and their URLs.

### Intel Beta and Legacy

Stable releases target Apple Silicon. Intel Beta targets macOS 14–26 and stays
on the beta channel. Tests run through Rosetta on Apple Silicon. Physical
Intel Mac compatibility remains unverified.

Before archiving an Intel build, Actions checks the CLI version through the
[Rosetta test launcher](BUILDING.md#checking-the-intel-app-under-rosetta).
Use that launcher for local GUI and CLI checks too. Only the original app in
`dist/intel-experimental/` belongs in the ZIP and DMG.

For eligible drafts after beta1, select both manual options on `beta`.
Selecting only the Intel option keeps both packages in Actions. Automatic runs, `main` and
stable tags exclude Intel. A failed Intel build or test blocks the combined draft.
Keep the workflow input `intel_experimental` and local command
[`bash Build-DMG.command intel-experimental`](BUILDING.md#intel-beta-package)
for Intel Beta packages. The Intel option cannot authorize a public beta
for a patch or minor update. Review Intel maintenance between major releases
separately. Keep existing Intel downloads available.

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

1. Check the draft target and Actions run. Download only the primary app ZIP
   for each architecture into a new folder. Add the release's `SHA256SUMS`
   or, for older releases, each matching `.zip.sha256`. Compare each ZIP in
   the draft with its trusted artifact digest. The signing tool checks every
   ZIP name it will sign against the manifest, including compatibility copies.
2. Run `python3 Tools/Sign-Updates.py /path/to/reviewed/*.zip`. The tool checks
   the archive name, checksum, app metadata and key against the checkout. It
   signs each ZIP once, signs a separate feed for each URL and verifies the
   signatures locally.
3. Attach each resulting `.xml` to the matching draft alongside its unchanged ZIP.
   For `1.1.0-beta1`, expect four XML files for the two architectures.
   Check the printed tag, filenames and architecture. Changing a signed file
   requires signing it again. If any ZIP or DMG changes, regenerate the
   manifest and check it against the reviewed artifacts before publication.

The build scripts derive `CFBundleVersion` from the public version.
The feed names match the ZIP stems. Each signed feed targets one architecture
and release. A Sparkle signature does not provide Apple notarization.

## Channel selection in the app

On Apple Silicon, choose **Beta** or **Stable** in Settings → Updates. The choice is saved in
`swift-updates-v1.json`. Existing `dev` preferences map to Beta. The Intel app
and CLI check Beta even if a previous installation saved Stable. Reading this
preference leaves it intact for Apple Silicon. Changing channels keeps playback
and schedules intact.

Cinder checks GitHub at launch. **Later** defers the download. Beta recognizes
published `X.Y.Z-beta` and `X.Y.Z-betaN` tags plus the original
`test-X.Y.Z-betaN-<sha>` format. Stable accepts `X.Y.Z` and the older
`X.Y.Z-stable` and `vX.Y.Z` forms. Downloads keep the original tag. For a newer version,
the app and CLI compare the release tag with `beta` or `main` on GitHub. A
tag outside the selected branch is skipped. Drafts, old dev tags and Actions
artifacts are excluded. On Apple Silicon, switch to Stable in `1.1.0-beta1` or later
to receive `1.1.0`. The app name can change because the bundle identifier stays the same.
When no stable release exists, the app reports an empty channel.

In 1.1.0 betas that include the release notice, the app checks the same
GitHub listing for a published 1.x Stable tag on `main` with an Apple Silicon
DMG. The notice takes priority over a beta prompt once per launch. **Later**
keeps Beta selected and leaves the notice in Settings → Updates.
**Switch to Stable** saves the selection and opens Updates for a fresh check.
Installation requires a separate action. Intel Beta and CLI checks stay on
the selected channel and never prompt for this switch.

For older clients, include the
[manual switch and DMG installation steps](INSTALLING.md#installing-cinder-110).
Keep the upgrade test matrix in this guide and omit historical build
numbers from the release posts.

**Download DMG** requests the matching release asset only on demand. Cinder checks
the byte count and GitHub's SHA-256 digest before saving it to Downloads. A missing
digest or a mismatch stops the transfer. **Show in Finder** reveals the saved file.
**Install Now** is available for a matching ZIP and signed feed on standard
builds. Sparkle verifies both signatures before extracting the app. Widget
builds keep manual installation to avoid silently losing the extension.
Playback, output checks and pending schedules block installation. Installing
locks playback until Cinder reopens or the update ends.

## Automation

The repository uses one workflow, `.github/workflows/build.yml`. Branch pushes
and pull requests run only step 1. After the [build review](#when-to-build), choose
`dev` under Actions → Build → Run workflow to start staging validation. The
commit threshold and urgent patch exception are checked during review.
Stable version tags also trigger app builds. There is no always-on
server or scheduled build.

Source checks and release draft jobs use `ubuntu-24.04` explicitly so a change to
`ubuntu-latest` does not switch their OS version. GitHub still updates packages
within that image. The app itself is built on the `xcode-27` macOS runner.

1. Check metadata, translations, music hashes, Bash syntax, and branch/tag policy.
2. Prepare dependencies on GitHub's `xcode-27` arm64 runner.
3. Run the separate Swift 6 check, default-mode XCTest, and release-configuration app build.
4. Store the verified DMG, app ZIP with executable permissions and checksums in Actions.
   When requested on `beta`, repeat the default-mode tests and packaging for Intel Beta.
5. Create a stable draft for an approved version tag or a prerelease draft
   for an eligible public beta requested on `beta`. Both require manual publication.

New push/PR checks cancel older checks of the same event kind and branch. A manual
or tag build already in progress is allowed to finish. Logs are
retained for 7 days and app artifacts for 14 days; neither build products nor local
working records belong in the repository. The Actions run links to the
exact commit behind a staging build. The beta app displays
`Cinder (Beta)` and the public version from `VERSION`.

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
   [Feedback and next checks](../ROADMAP.md#feedback-and-next-checks). Summarize
   [verified behavior and limits](../ROADMAP.md#compatibility-and-limits) before
   closing an item. Keep device listening and long-session checks open until
   tested. Keep detailed logs, test histories and private paths local.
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

Use the public version in release copy, app and CLI. Keep one change history
per public version.

## Promoting a version

Prepare the stable commit from the reviewed source. Keep the app identifier
`local.chu.cinder` and settings directory `Swinder` across channel changes.

Update `VERSION`, the Swift identity in `Sources/CinderCore/Models.swift`,
`changelog.json` and the draft notes together. The build scripts derive the
marketing version, channel, app name and numeric bundle version from `VERSION`.
The app, widget, installer and Sparkle feed share the same numeric order.
The stable build sorts above any betas with the same base version. Never
assign a separate build number.

Once the source meets the [release criteria](../ROADMAP.md), commit the
stable identity and notes as `Prepare X.Y.Z` on the line destined for `main`.
Keep the stable commit off `dev` and `beta`. After the commit reaches `main`,
tag it with the exact `VERSION` value, such as `1.1.1`. Do not move or
overwrite tags. Release checks reject invalid tags, development version tags,
and commits that are not included in `main`.

Automated builds currently use ad-hoc signing. Review device results and release
notes, then prepare Developer ID signed and notarized files before publishing.
The [stable draft](RELEASE-DRAFT.md) introduces Cinder as an
audio burn-in app. Check the description against that version's actual features,
explain how to install and upgrade, and list known limitations and feedback links.
For later releases, summarize changes since the previous stable version in the
highlights. Verify device playback, scheduling, upgrades, long sessions and the
seven built-in tracks against the roadmap before publication.
Replace the ad hoc packages with reviewed distribution packages.

## Beta numbering

The initial public beta series ends at `1.1.0-beta1`. The next version
eligible for a new public beta series is `2.0.0`.

For major versions starting at `2.0.0`, both minor and patch numbers must
be zero. Start with `2.0.0-beta`, then use `beta0`, `beta1` and `beta2`
as needed. An additional beta requires a description in **Critical bug**.
This input cannot open a closed series or authorize a minor or patch beta.

Actions checks the release list before allocating a Mac and again before
creating the beta draft. A published stable release closes the matching
series. A tag alone or an unpublished stable draft leaves it open.
Before publishing manually, confirm the series is still open and the
draft targets the reviewed commit. Existing drafts and tags stay in place.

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
