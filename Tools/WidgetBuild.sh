#!/bin/bash
# Sourced after Build-Identity.sh and the macOS toolchain preflight.
# The extension is a separate executable, never linked into the audio host.
cinder_compile_widget() {
    local output="$1" mode="$2"
    shift 2
    mkdir -p "$(dirname "$output")"
    xcrun swiftc -parse-as-library -application-extension -module-name CinderWidgets \
        -swift-version "$mode" -strict-concurrency=complete -O \
        -target "$TARGET_ARCH-apple-macos$MINIMUM_MACOS" -sdk "$SDKROOT" \
        "$@" -o "$output"
    test "$(lipo -archs "$output")" = "$TARGET_ARCH"
}

# Use a macOS team-prefixed group. Derive it from the actual signature, never
# from a checked-in account identifier or a guessed container path.
cinder_embed_widget() {
    local app="$1" executable="$2" identity="$3" work="$4"
    local extension="$app/Contents/PlugIns/CinderWidgets.appex" team group
    mkdir -p "$extension/Contents/MacOS" "$work"
    mkdir -p "$extension/Contents/Resources"
    cp -R Widgets/*.lproj "$extension/Contents/Resources/"
    cp "$executable" "$extension/Contents/MacOS/CinderWidgets"
    codesign --force --timestamp=none --sign "$identity" "$extension/Contents/MacOS/CinderWidgets"
    team="$(codesign -dv "$extension/Contents/MacOS/CinderWidgets" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    if [[ ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "Widget builds need a signing identity with an Apple Developer team." >&2
        return 1
    fi
    group="$team.$BUNDLE_ID.widgets"
    plutil -insert CinderWidgetGroup -string "$group" "$app/Contents/Info.plist"
    cat > "$extension/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleDisplayName</key><string>Cinder</string>
<key>CFBundleExecutable</key><string>CinderWidgets</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID.widgets</string>
<key>CFBundleName</key><string>CinderWidgets</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>$MARKETING_VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_VERSION</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>$MINIMUM_MACOS</string>
<key>CinderWidgetGroup</key><string>$group</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
</dict></dict></plist>
PLIST
    cat > "$work/host.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>$group</string></array>
</dict></plist>
PLIST
    cp "$work/host.plist" "$work/extension.plist"
    plutil -insert 'com\.apple\.security\.app-sandbox' -bool YES "$work/extension.plist"
    codesign --force --timestamp=none --sign "$identity" --entitlements "$work/extension.plist" "$extension"
    codesign --force --timestamp=none --sign "$identity" --entitlements "$work/host.plist" "$app"
    codesign --verify --strict "$extension"
    codesign --verify --deep --strict "$app"
}
