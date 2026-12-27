#!/bin/bash
set -euo pipefail

PROJECT_DIR=$(cd "$(dirname "$0")" && pwd -P)
cd "$PROJECT_DIR"

APP_NAME="Lithe"
BUILD_DIR=".build"
VERSION=$(tr -d '[:space:]' < VERSION)
DMG_NAME="$APP_NAME-$VERSION.dmg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
CHECKSUM_PATH="$DMG_PATH.sha256"
DMG_SETTINGS="$PROJECT_DIR/dmg_settings.py"
DMG_BACKGROUND="$PROJECT_DIR/dmg_background.png"
DMG_BACKGROUND_2X="$PROJECT_DIR/dmg_background@2x.png"
RELEASE_MODE=false

if [[ ${1:-} == "--release" ]]; then
    RELEASE_MODE=true
elif [[ $# -ne 0 ]]; then
    echo "Usage: $0 [--release]" >&2
    exit 2
fi

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "VERSION must use MAJOR.MINOR.PATCH." >&2
    exit 1
fi

if [[ "$RELEASE_MODE" == true ]]; then
    if [[ -z ${LITHE_SIGN_IDENTITY:-} || ${LITHE_SIGN_IDENTITY:-} == "-" ]]; then
        echo "--release requires LITHE_SIGN_IDENTITY with an Apple signing identity." >&2
        exit 1
    fi
    if [[ ${LITHE_SIGN_IDENTITY} != Apple\ Development:* ]]; then
        echo "--release requires an Apple Development signing identity." >&2
        exit 1
    fi
fi

if ! python3 -c "import dmgbuild" 2>/dev/null; then
    echo "dmgbuild is required. Install with: python3 -m pip install --user dmgbuild" >&2
    exit 1
fi

for required_dmg_asset in "$DMG_SETTINGS" "$DMG_BACKGROUND" "$DMG_BACKGROUND_2X"; do
    if [[ ! -s "$required_dmg_asset" ]]; then
        echo "Missing required DMG asset: $required_dmg_asset" >&2
        exit 1
    fi
done

mkdir -p "$BUILD_DIR"
MOUNT_DIR=$(mktemp -d "$BUILD_DIR/dmg-mount.XXXXXX")
IS_MOUNTED=false

cleanup() {
    if [[ "$IS_MOUNTED" == true ]]; then
        hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
    fi
    case "$MOUNT_DIR" in
        .build/dmg-mount.*) /bin/rm -rf -- "$MOUNT_DIR" ;;
    esac
}
trap cleanup EXIT INT TERM

./build.sh

APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
APP_VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP_BUNDLE/Contents/Info.plist")
APP_BUILD=$(plutil -extract CFBundleVersion raw "$APP_BUNDLE/Contents/Info.plist")
if [[ "$APP_VERSION" != "$VERSION" || "$APP_BUILD" != "$VERSION" ]]; then
    echo "Built app version does not match VERSION." >&2
    exit 1
fi
if [[ "$RELEASE_MODE" == true ]]; then
    SIGNATURE_DETAILS=$(codesign --display --verbose=4 "$APP_BUNDLE" 2>&1)
    if ! grep -Fq "Authority=${LITHE_SIGN_IDENTITY}" <<< "$SIGNATURE_DETAILS"; then
        echo "The built app does not use the requested signing identity." >&2
        exit 1
    fi
fi

case "$DMG_PATH" in
    .build/Lithe-[0-9]*.[0-9]*.[0-9]*.dmg) /bin/rm -f -- "$DMG_PATH" "$CHECKSUM_PATH" ;;
    *) echo "Refusing unexpected DMG path: $DMG_PATH" >&2; exit 1 ;;
esac

python3 -m dmgbuild \
    -s "$DMG_SETTINGS" \
    -D "app=$APP_BUNDLE" \
    -D "background=$DMG_BACKGROUND" \
    "$APP_NAME" \
    "$DMG_PATH"

hdiutil verify "$DMG_PATH" >/dev/null
hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT_DIR" "$DMG_PATH" >/dev/null
IS_MOUNTED=true
test -d "$MOUNT_DIR/$APP_NAME.app"
test -L "$MOUNT_DIR/Applications"
test -x "$MOUNT_DIR/$APP_NAME.app/Contents/Helpers/lithe"
codesign --verify --strict "$MOUNT_DIR/$APP_NAME.app/Contents/Helpers/lithe"
test -x "$MOUNT_DIR/$APP_NAME.app/Contents/PlugIns/LitheFinderSync.appex/Contents/MacOS/LitheFinderSync"
codesign --verify --strict "$MOUNT_DIR/$APP_NAME.app/Contents/PlugIns/LitheFinderSync.appex"
test -f "$MOUNT_DIR/$APP_NAME.app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
codesign --verify --deep --strict "$MOUNT_DIR/$APP_NAME.app/Contents/Frameworks/Sparkle.framework"
test -s "$MOUNT_DIR/$APP_NAME.app/Contents/Resources/AI/ai-setup.md"
test -s "$MOUNT_DIR/$APP_NAME.app/Contents/Resources/AI/SKILL.md"
codesign --verify --deep --strict "$MOUNT_DIR/$APP_NAME.app"
MOUNTED_VERSION=$(plutil -extract CFBundleShortVersionString raw "$MOUNT_DIR/$APP_NAME.app/Contents/Info.plist")
[[ "$MOUNTED_VERSION" == "$VERSION" ]]
hdiutil detach "$MOUNT_DIR" >/dev/null
IS_MOUNTED=false

shasum -a 256 "$DMG_PATH" > "$CHECKSUM_PATH"
echo "Packaged $DMG_PATH"
echo "Checksum $CHECKSUM_PATH"
