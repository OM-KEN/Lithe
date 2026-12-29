#!/bin/bash
set -euo pipefail

APP_NAME="Lithe"
HELPER_NAME="lithe"
EXTENSION_NAME="LitheFinderSync"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
FRAMEWORKS_DIR="$APP_BUNDLE/Contents/Frameworks"
HELPERS_DIR="$APP_BUNDLE/Contents/Helpers"
PLUGINS_DIR="$APP_BUNDLE/Contents/PlugIns"
APPEX_BUNDLE="$PLUGINS_DIR/$EXTENSION_NAME.appex"
APPEX_MACOS_DIR="$APPEX_BUNDLE/Contents/MacOS"
APPEX_RESOURCES_DIR="$APPEX_BUNDLE/Contents/Resources"
RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"
SPARKLE_FRAMEWORK_SRC="Vendor/Sparkle/Sparkle.framework"
SPARKLE_FRAMEWORK_DST="$FRAMEWORKS_DIR/Sparkle.framework"
APP_ICON="AppIcon.icns"
APP_ICON_BUNDLE="AppIcon.icon"
LOGO_MARK="$APP_ICON_BUNDLE/Assets/motif.png"
ACTOOL_OUT_DIR="$BUILD_DIR/actool-out"
APP_EXECUTABLE="$(pwd -P)/$MACOS_DIR/$APP_NAME"
HELPER_EXECUTABLE="$(pwd -P)/$HELPERS_DIR/$HELPER_NAME"
EXTENSION_EXECUTABLE="$(pwd -P)/$APPEX_MACOS_DIR/$EXTENSION_NAME"
EXTENSION_SOURCE="FinderSyncExtension/FinderSync.swift"
EXTENSION_PLIST="FinderSyncExtension/Info.plist"
EXTENSION_ENTITLEMENTS="FinderSyncExtension/FinderSync.entitlements"
EXTENSION_MENU_ICON="FinderSyncExtension/LitheMenuIcon.pdf"
LOCALIZATIONS=(zh-Hans zh-Hant en)
APP_L10N_DIR="Resources"
EXTENSION_L10N_DIR="FinderSyncExtension/Resources"
AI_SETUP_DOC="docs/ai-setup.md"
AI_SKILL_DOC="skills/lithe/SKILL.md"
VERSION=$(tr -d '[:space:]' < VERSION)
SIGN_IDENTITY=${LITHE_SIGN_IDENTITY:--}
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    CODESIGN_ARGS=(
        --force
        --sign "$SIGN_IDENTITY"
    )
else
    CODESIGN_ARGS=(
        --force
        --sign "$SIGN_IDENTITY"
        --options runtime
    )
fi
REQUIRED_TOOLS=(
    oxipng
    pngquant
    cjpegli
    jpegtran
    cwebp
)

REQUIRED_LICENSES=(
    OxiPNG-LICENSE.txt
    pngquant-COPYRIGHT.txt
    pngquant-Cargo.lock
    pngquant-DEPENDENCY-LICENSES.txt
    pngquant-SOURCE-MANIFEST.txt
    pngquant-lcms2-LICENSE.txt
    pngquant-libpng-LICENSE.txt
    Jpegli-LICENSE.txt
    Jpegli-PATENTS.txt
    Jpegli-NOTICE.txt
    Jpegli-apngdis-LICENSE.txt
    Jpegli-Highway-LICENSE.txt
    Jpegli-skcms-LICENSE.txt
    Jpegli-zlib-LICENSE.txt
    Jpegli-libpng-LICENSE.txt
    Jpegli-libjpeg-turbo-LICENSE.md
    libjpeg-turbo-LICENSE.md
    libjpeg-turbo-README.ijg
    libwebp-COPYING.txt
    libwebp-PATENTS.txt
    libwebp-libpng-LICENSE.txt
    Sparkle-LICENSE.txt
)

SOURCES=(
    Localization.swift
    LitheModels.swift
    FileLifecycle.swift
    ToolRunner.swift
    CompressionEngine.swift
    FinderExtensionManager.swift
    AppUpdateModels.swift
    AppUpdateService.swift
    ImportantUpdateWindowController.swift
    FeedbackSupport.swift
    SwissOpticsTheme.swift
    SessionModel.swift
    CompressionAnimationState.swift
    CompressionAnimationView.swift
    SystemActions.swift
    SessionCoordinator.swift
    ResultUI.swift
    InspectorUI.swift
    SettingsView.swift
    LitheApp.swift
)

HELPER_SOURCES=(
    Localization.swift
    LitheModels.swift
    FileLifecycle.swift
    ToolRunner.swift
    CompressionEngine.swift
    HeadlessCompression.swift
    LitheMCPServer.swift
    LitheCLI.swift
)

escape_ere() {
    printf '%s' "$1" | sed -e 's/[][\.|$(){}?+*^]/\\&/g'
}

require_nonempty_file() {
    local file=$1
    if [[ ! -s "$file" ]]; then
        echo "缺少必需文件或文件为空: $file" >&2
        exit 1
    fi
}

verify_system_dependencies() {
    local executable=$1
    local dependencies
    local dependency

    dependencies=$(otool -L "$executable")
    while IFS= read -r dependency; do
        [[ -z "$dependency" ]] && continue
        case "$dependency" in
            /usr/lib/*|/System/Library/*) ;;
            *)
                echo "工具包含非系统动态依赖: $executable -> $dependency" >&2
                exit 1
                ;;
        esac
    done < <(printf '%s\n' "$dependencies" | awk '/^[[:space:]]/ { print $1 }')
}

verify_tool_binary() {
    local executable=$1
    require_nonempty_file "$executable"
    if [[ ! -x "$executable" ]]; then
        echo "必需工具不可执行: $executable" >&2
        exit 1
    fi
    lipo "$executable" -verify_arch arm64
    lipo "$executable" -verify_arch x86_64
    verify_system_dependencies "$executable"
}

verify_no_ui_frameworks() {
    local executable=$1
    local ui_deps
    ui_deps=$(otool -L "$executable" | grep -E '/(AppKit|SwiftUI|MetalKit|FinderSync|Sparkle)\.framework/' || true)
    if [[ -n "$ui_deps" ]]; then
        echo "无头辅助工具不应链接 UI 框架: $executable -> $ui_deps" >&2
        exit 1
    fi
}

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "VERSION 必须是 MAJOR.MINOR.PATCH" >&2
    exit 1
fi

APP_EXE_PATTERN="^$(escape_ere "$APP_EXECUTABLE")( |$)"
HELPER_EXE_PATTERN="^$(escape_ere "$HELPER_EXECUTABLE")( |$)"
EXTENSION_EXE_PATTERN="^$(escape_ere "$EXTENSION_EXECUTABLE")( |$)"

if running_pids=$(/usr/bin/pgrep -f "$APP_EXE_PATTERN" 2>/dev/null); then
    echo "检测到正在运行的 Lithe 构建产物（PID: ${running_pids//$'\n'/, }）。" >&2
    echo "请先关闭 Lithe，确认会话进程退出后再构建；拒绝覆盖正在执行的 App。" >&2
    exit 1
fi

if helper_pids=$(/usr/bin/pgrep -f "$HELPER_EXE_PATTERN" 2>/dev/null); then
    echo "检测到正在运行的 lithe CLI/MCP 辅助进程（PID: ${helper_pids//$'\n'/, }）。" >&2
    echo "请先结束相关 lithe 进程后再构建；拒绝覆盖正在执行的辅助工具。" >&2
    exit 1
fi

if extension_pids=$(/usr/bin/pgrep -f "$EXTENSION_EXE_PATTERN" 2>/dev/null); then
    echo "检测到正在运行的 Lithe 访达扩展进程（PID: ${extension_pids//$'\n'/, }）。" >&2
    echo "请先禁用或结束该扩展进程后再构建；拒绝覆盖正在执行的插件。" >&2
    exit 1
fi

require_nonempty_file LICENSE
require_nonempty_file THIRD_PARTY_NOTICES.md
require_nonempty_file "$APP_ICON"
require_nonempty_file "$APP_ICON_BUNDLE/icon.json"
require_nonempty_file "$APP_ICON_BUNDLE/Assets/motif.png"
require_nonempty_file "$AI_SETUP_DOC"
require_nonempty_file "$AI_SKILL_DOC"
require_nonempty_file "$EXTENSION_SOURCE"
require_nonempty_file "$EXTENSION_PLIST"
require_nonempty_file "$EXTENSION_ENTITLEMENTS"
require_nonempty_file "$EXTENSION_MENU_ICON"
for lang in "${LOCALIZATIONS[@]}"; do
    for table in Localizable.strings InfoPlist.strings; do
        require_nonempty_file "$APP_L10N_DIR/$lang.lproj/$table"
        plutil -lint "$APP_L10N_DIR/$lang.lproj/$table" >/dev/null
        require_nonempty_file "$EXTENSION_L10N_DIR/$lang.lproj/$table"
        plutil -lint "$EXTENSION_L10N_DIR/$lang.lproj/$table" >/dev/null
    done
done
require_nonempty_file "$SPARKLE_FRAMEWORK_SRC/Versions/B/Sparkle"
lipo "$SPARKLE_FRAMEWORK_SRC/Versions/B/Sparkle" -verify_arch arm64
lipo "$SPARKLE_FRAMEWORK_SRC/Versions/B/Sparkle" -verify_arch x86_64
for tool in "${REQUIRED_TOOLS[@]}"; do
    verify_tool_binary "Vendor/bin/$tool"
done
for license in "${REQUIRED_LICENSES[@]}"; do
    require_nonempty_file "Vendor/licenses/$license"
done

case "$APP_BUNDLE" in
    .build/Lithe.app) /bin/rm -rf -- "$APP_BUNDLE" ;;
    *) echo "拒绝删除异常构建目录: $APP_BUNDLE" >&2; exit 1 ;;
esac
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$HELPERS_DIR" "$APPEX_MACOS_DIR" "$APPEX_RESOURCES_DIR" "$RESOURCES_DIR/Tools" "$RESOURCES_DIR/Licenses" "$RESOURCES_DIR/AI"

COMMON_SWIFTC_ARGS=(
    -O
    -F Vendor/Sparkle
    -framework Accelerate
    -framework AppKit
    -framework SwiftUI
    -framework FinderSync
    -framework Sparkle
    -framework ImageIO
    -framework CoreImage
    -framework UniformTypeIdentifiers
    -framework CryptoKit
    -framework MetalKit
    -lz
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
)

HELPER_SWIFTC_ARGS=(
    -O
    -framework Accelerate
    -framework Foundation
    -framework CoreGraphics
    -framework CoreImage
    -framework ImageIO
    -framework UniformTypeIdentifiers
    -framework CryptoKit
    -lz
)

require_nonempty_file CompressionAnimation.metal
cp CompressionAnimation.metal "$RESOURCES_DIR/CompressionAnimation.metal"

ARCH_BINARIES=()
for arch in arm64 x86_64; do
    binary="$BUILD_DIR/$APP_NAME-$arch"
    swiftc \
        -o "$binary" \
        -target "$arch-apple-macosx14.0" \
        "${COMMON_SWIFTC_ARGS[@]}" \
        "${SOURCES[@]}"
    ARCH_BINARIES+=("$binary")
done
lipo -create "${ARCH_BINARIES[@]}" -output "$MACOS_DIR/$APP_NAME"
rm -f "${ARCH_BINARIES[@]}"
lipo "$MACOS_DIR/$APP_NAME" -verify_arch arm64
lipo "$MACOS_DIR/$APP_NAME" -verify_arch x86_64

HELPER_ARCH_BINARIES=()
for arch in arm64 x86_64; do
    helper_binary="$BUILD_DIR/$HELPER_NAME-$arch"
    swiftc \
        -o "$helper_binary" \
        -target "$arch-apple-macosx14.0" \
        "${HELPER_SWIFTC_ARGS[@]}" \
        "${HELPER_SOURCES[@]}"
    HELPER_ARCH_BINARIES+=("$helper_binary")
done
lipo -create "${HELPER_ARCH_BINARIES[@]}" -output "$HELPERS_DIR/$HELPER_NAME"
rm -f "${HELPER_ARCH_BINARIES[@]}"
strip -x "$HELPERS_DIR/$HELPER_NAME"
chmod 755 "$HELPERS_DIR/$HELPER_NAME"
lipo "$HELPERS_DIR/$HELPER_NAME" -verify_arch arm64
lipo "$HELPERS_DIR/$HELPER_NAME" -verify_arch x86_64

EXTENSION_ARCH_BINARIES=()
for arch in arm64 x86_64; do
    extension_binary="$BUILD_DIR/$EXTENSION_NAME-$arch"
    swiftc \
        -O \
        -module-name "$EXTENSION_NAME" \
        -application-extension \
        -parse-as-library \
        -target "$arch-apple-macosx14.0" \
        -framework AppKit \
        -framework FinderSync \
        -Xlinker -e -Xlinker _NSExtensionMain \
        -o "$extension_binary" \
        "$EXTENSION_SOURCE"
    EXTENSION_ARCH_BINARIES+=("$extension_binary")
done
lipo -create "${EXTENSION_ARCH_BINARIES[@]}" -output "$APPEX_MACOS_DIR/$EXTENSION_NAME"
rm -f "${EXTENSION_ARCH_BINARIES[@]}"
strip -x "$APPEX_MACOS_DIR/$EXTENSION_NAME"
chmod 755 "$APPEX_MACOS_DIR/$EXTENSION_NAME"
lipo "$APPEX_MACOS_DIR/$EXTENSION_NAME" -verify_arch arm64
lipo "$APPEX_MACOS_DIR/$EXTENSION_NAME" -verify_arch x86_64

cp "$EXTENSION_PLIST" "$APPEX_BUNDLE/Contents/Info.plist"
cp "$EXTENSION_MENU_ICON" "$APPEX_RESOURCES_DIR/LitheMenuIcon.pdf"
for lang in "${LOCALIZATIONS[@]}"; do
    mkdir -p "$APPEX_RESOURCES_DIR/$lang.lproj"
    for table in Localizable.strings InfoPlist.strings; do
        cp "$EXTENSION_L10N_DIR/$lang.lproj/$table" "$APPEX_RESOURCES_DIR/$lang.lproj/$table"
    done
done
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APPEX_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APPEX_BUNDLE/Contents/Info.plist"

cp Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp "$APP_ICON" "$RESOURCES_DIR/AppIcon.icns"
cp "$LOGO_MARK" "$RESOURCES_DIR/LitheLogoMark.png"
cp "$EXTENSION_MENU_ICON" "$RESOURCES_DIR/LitheMenuIcon.pdf"
for lang in "${LOCALIZATIONS[@]}"; do
    mkdir -p "$RESOURCES_DIR/$lang.lproj"
    for table in Localizable.strings InfoPlist.strings; do
        cp "$APP_L10N_DIR/$lang.lproj/$table" "$RESOURCES_DIR/$lang.lproj/$table"
    done
done
rm -rf "$ACTOOL_OUT_DIR"
mkdir -p "$ACTOOL_OUT_DIR"
xcrun actool "$APP_ICON_BUNDLE" \
    --compile "$ACTOOL_OUT_DIR" \
    --app-icon AppIcon \
    --enable-on-demand-resources NO \
    --development-region zh-Hans \
    --target-device mac \
    --platform macosx \
    --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$ACTOOL_OUT_DIR/partial.plist" >/dev/null
cp "$ACTOOL_OUT_DIR/Assets.car" "$RESOURCES_DIR/Assets.car"
rm -rf "$ACTOOL_OUT_DIR"
cp LICENSE "$RESOURCES_DIR/LICENSE"
cp THIRD_PARTY_NOTICES.md "$RESOURCES_DIR/THIRD_PARTY_NOTICES.md"
cp "$AI_SETUP_DOC" "$RESOURCES_DIR/AI/ai-setup.md"
cp "$AI_SKILL_DOC" "$RESOURCES_DIR/AI/SKILL.md"
for license in "${REQUIRED_LICENSES[@]}"; do
    cp "Vendor/licenses/$license" "$RESOURCES_DIR/Licenses/$license"
done
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APP_BUNDLE/Contents/Info.plist"

for tool in "${REQUIRED_TOOLS[@]}"; do
    source_tool="Vendor/bin/$tool"
    destination="$RESOURCES_DIR/Tools/$tool"
    cp "$source_tool" "$destination"
    codesign "${CODESIGN_ARGS[@]}" "$destination"
done

codesign "${CODESIGN_ARGS[@]}" "$HELPERS_DIR/$HELPER_NAME"
codesign "${CODESIGN_ARGS[@]}" --entitlements "$EXTENSION_ENTITLEMENTS" "$APPEX_BUNDLE"
ditto "$SPARKLE_FRAMEWORK_SRC" "$SPARKLE_FRAMEWORK_DST"
codesign "${CODESIGN_ARGS[@]}" "$SPARKLE_FRAMEWORK_DST/Versions/B/XPCServices/Installer.xpc"
codesign "${CODESIGN_ARGS[@]}" "$SPARKLE_FRAMEWORK_DST/Versions/B/XPCServices/Downloader.xpc"
codesign "${CODESIGN_ARGS[@]}" "$SPARKLE_FRAMEWORK_DST/Versions/B/Autoupdate"
codesign "${CODESIGN_ARGS[@]}" "$SPARKLE_FRAMEWORK_DST/Versions/B/Updater.app"
codesign "${CODESIGN_ARGS[@]}" "$SPARKLE_FRAMEWORK_DST"
codesign "${CODESIGN_ARGS[@]}" "$APP_BUNDLE"

for tool in "${REQUIRED_TOOLS[@]}"; do
    embedded_tool="$RESOURCES_DIR/Tools/$tool"
    verify_tool_binary "$embedded_tool"
    codesign --verify --strict "$embedded_tool"
done
verify_tool_binary "$HELPERS_DIR/$HELPER_NAME"
verify_no_ui_frameworks "$HELPERS_DIR/$HELPER_NAME"
codesign --verify --strict "$HELPERS_DIR/$HELPER_NAME"
verify_tool_binary "$APPEX_MACOS_DIR/$EXTENSION_NAME"
codesign --verify --strict "$APPEX_BUNDLE"
lipo "$SPARKLE_FRAMEWORK_DST/Versions/B/Sparkle" -verify_arch arm64
lipo "$SPARKLE_FRAMEWORK_DST/Versions/B/Sparkle" -verify_arch x86_64
codesign --verify --deep --strict "$SPARKLE_FRAMEWORK_DST"
cmp -s LICENSE "$RESOURCES_DIR/LICENSE"
cmp -s THIRD_PARTY_NOTICES.md "$RESOURCES_DIR/THIRD_PARTY_NOTICES.md"
cmp -s "$APP_ICON" "$RESOURCES_DIR/AppIcon.icns"
cmp -s "$LOGO_MARK" "$RESOURCES_DIR/LitheLogoMark.png"
cmp -s "$EXTENSION_MENU_ICON" "$RESOURCES_DIR/LitheMenuIcon.pdf"
require_nonempty_file "$RESOURCES_DIR/Assets.car"
cmp -s "$EXTENSION_MENU_ICON" "$APPEX_RESOURCES_DIR/LitheMenuIcon.pdf"
for lang in "${LOCALIZATIONS[@]}"; do
    for table in Localizable.strings InfoPlist.strings; do
        app_strings="$RESOURCES_DIR/$lang.lproj/$table"
        ext_strings="$APPEX_RESOURCES_DIR/$lang.lproj/$table"
        require_nonempty_file "$app_strings"
        cmp -s "$APP_L10N_DIR/$lang.lproj/$table" "$app_strings"
        plutil -lint "$app_strings" >/dev/null
        require_nonempty_file "$ext_strings"
        cmp -s "$EXTENSION_L10N_DIR/$lang.lproj/$table" "$ext_strings"
        plutil -lint "$ext_strings" >/dev/null
    done
done
cmp -s "$AI_SETUP_DOC" "$RESOURCES_DIR/AI/ai-setup.md"
cmp -s "$AI_SKILL_DOC" "$RESOURCES_DIR/AI/SKILL.md"
cmp -s CompressionAnimation.metal "$RESOURCES_DIR/CompressionAnimation.metal"
for license in "${REQUIRED_LICENSES[@]}"; do
    embedded_license="$RESOURCES_DIR/Licenses/$license"
    require_nonempty_file "$embedded_license"
    cmp -s "Vendor/licenses/$license" "$embedded_license"
done
codesign --verify --deep --strict "$APP_BUNDLE"
echo "Built $APP_BUNDLE"
