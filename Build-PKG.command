#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./Build-Identity.sh

if [ "$#" -gt 1 ]; then echo "Usage: bash Build-PKG.command [app|cli]" >&2; exit 1; fi
case "${1-app}" in
    app)
        bash Build-App.command
        package="dist/$PRODUCT_NAME-v$PUBLIC_VERSION-personal.pkg"
        pkgbuild --component "dist/$APP_NAME.app" --install-location /Applications \
            --identifier "$BUNDLE_ID" --version "$BUILD_VERSION" "$package"
        ;;
    cli)
        source ./Check-Toolchain.sh
        cinder_check_toolchain
        cinder_check_identity
        python3 Tools/Validate-Source.py --sync-docs
        scratch="$PWD/.build/cli-preview"
        mkdir -p "$scratch" dist
        export CINDER_SWIFT6=0
        args=("${CINDER_SWIFT_ARGS[@]}" --scratch-path "$scratch/package" -j 3
              -Xswiftc -DCINDER_CLI_ONLY -Xlinker -dead_strip_dylibs)
        xcrun swift test "${args[@]}" --filter 'Terminal|UpdateChannel' 2>&1 | tee "$scratch/tests.log"
        xcrun swift build "${args[@]}" -c release --product Cinder 2>&1 | tee "$scratch/build.log"
        bin="$(xcrun swift build "${args[@]}" -c release --show-bin-path)"
        stage="$(mktemp -d "$scratch/pkg.XXXXXX")"
        trap 'rm -rf "$stage"' EXIT
        root="$stage/payload"
        location="/usr/local/libexec/cinder"
        cli="$root$location"
        mkdir -p "$cli" "$root/private/etc/paths.d"
        install -m 755 "$bin/Cinder" "$cli/cinder"
        ditto "$bin/Cinder_CinderApp.bundle" "$cli/Cinder_CinderApp.bundle"
        printf '%s\n' "$location" > "$root/private/etc/paths.d/$BUNDLE_ID.cli"
        cinder_check_resources "$cli/Cinder_CinderApp.bundle"
        test "$(lipo -archs "$cli/cinder")" = "$TARGET_ARCH"
        codesign --verify --strict "$cli/cinder"
        otool -L "$cli/cinder" > "$stage/libraries"
        if grep -q 'Sparkle.framework' "$stage/libraries"; then
            echo "Standalone CLI still requires Sparkle." >&2
            exit 1
        fi
        test "$("$cli/cinder" --version)" = "$PUBLIC_VERSION ($BUILD_VERSION)"
        "$cli/cinder" --help | grep -F 'Window controls require the app package.'
        # Never relocate the CLI resources into an existing Cinder app.
        pkgbuild --analyze --root "$root" "$stage/components.plist"
        plutil -replace 0.BundleIsRelocatable -bool false "$stage/components.plist"
        package="dist/$PRODUCT_NAME-CLI-v$PUBLIC_VERSION-$TARGET_ARCH.pkg"
        pkgbuild --root "$root" --component-plist "$stage/components.plist" --install-location / \
            --identifier "$BUNDLE_ID.cli" --version "$BUILD_VERSION" "$package"
        ;;
    *) echo "Usage: bash Build-PKG.command [app|cli]" >&2; exit 1 ;;
esac
echo "Built unsigned local installer: $package"
