#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./Build-Identity.sh
source ./Check-Toolchain.sh
source ./Tools/WidgetBuild.sh
cinder_configure_app_build "$@"
cinder_check_toolchain
cinder_check_identity
python3 Tools/Validate-Source.py --sync-docs
cinder_check_resources Sources/CinderApp/Resources
version="$PUBLIC_VERSION"
# Development apps use the reviewed Swift 5 source mode plus complete checks.
# The explicit Swift 6 migration probe uses its own scratch directory.
export CINDER_SWIFT6=0
scratch="$CINDER_APP_SCRATCH"
mkdir -p "$scratch"
cinder_compile_widget "$scratch/CinderWidgets" 6 Sources/CinderApp/WidgetSnapshot.swift Widgets/*.swift
if [ "$CINDER_BUILD_VARIANT" = intel-experimental ]; then
    # Xcode 27's SwiftPM test helper is arm64-only. Run the XCTest bundles with
    # the universal XCTest runner's Intel slice instead.
    xcrun swift build "${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" --build-tests --disable-swift-testing 2>&1 | tee "$scratch/tests-build.log"
    test_bin="$(xcrun swift build "${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" --show-bin-path)"
    shopt -s nullglob
    test_bundles=("$test_bin"/*.xctest)
    shopt -u nullglob
    if [ "${#test_bundles[@]}" -eq 0 ]; then echo "No Intel XCTest bundles found."; exit 1; fi
    xctest="$(xcrun --find xctest)"
    for test_bundle in "${test_bundles[@]}"; do
        arch -x86_64 "$xctest" "$test_bundle" || exit "$?"
    done 2>&1 | tee "$scratch/tests.log"
else
    xcrun swift test "${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" 2>&1 | tee "$scratch/tests.log"
fi
xcrun swift build "${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" -c release 2>&1 | tee "$scratch/build.log"
bin="$(xcrun swift build "${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" -c release --show-bin-path)"
if [ "$(lipo -archs "$bin/Cinder")" != "$TARGET_ARCH" ]; then echo "Expected a $TARGET_ARCH app."; exit 1; fi
stage="$(mktemp -d "$PWD/.build/cinder-app.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/$APP_NAME.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$CINDER_APP_OUTPUT"
cp "$bin/Cinder" "$app/Contents/MacOS/$PRODUCT_NAME"
install -m 755 Tools/Cinder.command "$app/Contents/Resources/Cinder.command"
# Keep Sparkle's signed helpers and framework symlinks intact.
sparkle="$scratch/package/artifacts/sparkle/Sparkle"
framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
codesign --verify --deep --strict "$framework"
lipo -verify_arch "$TARGET_ARCH" "$framework/Sparkle"
ditto "$bin/Cinder_CinderApp.bundle" "$app/Contents/Resources/Cinder_CinderApp.bundle"
resources="$app/Contents/Resources/Cinder_CinderApp.bundle"
cinder_check_resources "$resources"
# Several test releases can share one public version. GitHub's release
# created_at for these tags is the timestamp of the source commit.
source_revision="$(git rev-parse --verify HEAD 2>/dev/null || true)"
source_timestamp="$(git log -1 --format=%ct 2>/dev/null || true)"
if [[ ! "$source_revision" =~ ^[0-9a-f]{40}$ || ! "$source_timestamp" =~ ^[0-9]+$ ]]; then
    source_revision=""
    source_timestamp="$(date +%s)"
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CinderSettingsDirectory</key><string>$SETTINGS_DIRECTORY</string>
<key>CFBundleExecutable</key><string>$PRODUCT_NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$MARKETING_VERSION</string>
<key>CinderPublicVersion</key><string>$version</string>
<key>CinderReleaseChannel</key><string>$RELEASE_CHANNEL</string>
<key>CinderSourceRevision</key><string>$source_revision</string>
<key>CinderSourceTimestamp</key><integer>$source_timestamp</integer>
<key>CFBundleVersion</key><string>$BUILD_VERSION</string>
<key>LSMinimumSystemVersion</key><string>$MINIMUM_MACOS</string>
<key>LSArchitecturePriority</key><array><string>$TARGET_ARCH</string></array>
<key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUAllowsKeyRotationBeforeExtraction</key><false/>
<key>SUAllowsPackageUpdates</key><false/>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUAutomaticallyUpdate</key><false/>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleIconFile</key><string>Cinder</string>
<key>CFBundleIconName</key><string>Cinder</string>
</dict></plist>
PLIST
# Compile both the layered macOS icon and the fallback used by older systems.
xcrun actool Assets/Cinder.icon --compile "$app/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target "$MINIMUM_MACOS" \
    --app-icon Cinder --output-partial-info-plist "$stage/icon.plist" \
    --output-format human-readable-text --warnings --errors
for file in Assets.car Cinder.icns; do
    if [ ! -s "$app/Contents/Resources/$file" ]; then echo "Missing compiled icon: $file" >&2; exit 1; fi
done
plutil -lint "$app/Contents/Info.plist"
if [ -n "${CINDER_WIDGET_SIGN_IDENTITY:-}" ]; then
    cinder_embed_widget "$app" "$scratch/CinderWidgets" "$CINDER_WIDGET_SIGN_IDENTITY" "$stage/widget-sign"
else
    codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"
if [ -e "$CINDER_APP_OUTPUT/$APP_NAME.app" ]; then
    backup="$(mktemp -d "$PWD/.build/previous-app.XXXXXX")"
    mv "$CINDER_APP_OUTPUT/$APP_NAME.app" "$backup/"
fi
mv "$app" "$CINDER_APP_OUTPUT/$APP_NAME.app"
echo "Built: $CINDER_APP_OUTPUT/$APP_NAME.app"
echo "Development build: $PUBLIC_VERSION. macOS $MINIMUM_MACOS+, $TARGET_ARCH."
if [ "$CINDER_BUILD_VARIANT" = intel-experimental ]; then
    echo "Intel Beta for macOS 14–26. Tested through Rosetta only."
fi
if [ -n "${CINDER_WIDGET_SIGN_IDENTITY:-}" ]; then
    echo "Widget extension included. Local signing only. Not notarized."
else
    echo "Local ad-hoc signing only. No widget extension. Not Developer ID signed or notarized."
fi
