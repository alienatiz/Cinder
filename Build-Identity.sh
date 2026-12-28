# Cinder app identity. Reuse the Swift-test settings directory to preserve preferences.
PRODUCT_NAME="Cinder"
BUNDLE_ID="local.chu.cinder"
SETTINGS_DIRECTORY="Swinder"
PUBLIC_VERSION="$(cat VERSION)"
MARKETING_VERSION="${PUBLIC_VERSION%%-*}"
BUILD_VERSION="$(python3 Tools/release_version.py "$PUBLIC_VERSION")"
if [[ "$PUBLIC_VERSION" == *-beta* ]]; then
    RELEASE_CHANNEL="beta"
    APP_NAME="Cinder (Beta)"
else
    RELEASE_CHANNEL="stable"
    APP_NAME="Cinder"
fi
MINIMUM_MACOS="14.0"
TARGET_ARCH="arm64"
SPARKLE_PUBLIC_KEY="/L2Lw5MQPB3R5UTiLWLxLbO+zi7bXGgGZd322oVQCZc="
