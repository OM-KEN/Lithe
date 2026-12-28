#!/bin/bash
set -euo pipefail

umask 022

LIBWEBP_VERSION="1.6.0"
LIBWEBP_SHA256="e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"
LIBWEBP_URL="https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-${LIBWEBP_VERSION}.tar.gz"

LIBPNG_VERSION="1.6.58"
LIBPNG_SHA256="8c9b05b675ca7301a458df2c2e46f26e1d41ff36b8863f8c33530bc58c2e6225"
LIBPNG_URL="https://download.sourceforge.net/project/libpng/libpng16/${LIBPNG_VERSION}/libpng-${LIBPNG_VERSION}.tar.gz"

MACOS_DEPLOYMENT_TARGET="14.0"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK_DIR=$(mktemp -d /tmp/lithe-webp.XXXXXX)
ARCHIVE_DIR="$WORK_DIR/archives"
STAGE_DIR="$WORK_DIR/stage"

cleanup() {
    case "$WORK_DIR" in
        /tmp/lithe-webp.*)
            /bin/rm -rf -- "$WORK_DIR"
            ;;
        *)
            printf 'Refusing to remove unexpected work directory: %s\n' "$WORK_DIR" >&2
            ;;
    esac
}
trap cleanup EXIT

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "vendor-webp.sh must run on macOS." >&2
    exit 1
fi

for required_command in awk codesign curl file grep lipo otool python3 shasum sips tar vtool xcrun; do
    if ! command -v "$required_command" >/dev/null 2>&1; then
        printf 'Missing required command: %s\n' "$required_command" >&2
        exit 1
    fi
done

if [[ ! -x /usr/bin/make ]]; then
    echo "Missing required command: /usr/bin/make" >&2
    exit 1
fi

export LC_ALL=C
export ZERO_AR_DATE=1

SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
CLANG_BINARY="/usr/bin/clang"
AR_BINARY="/usr/bin/ar"
RANLIB_BINARY="/usr/bin/ranlib"
LIPO_BINARY=$(xcrun --find lipo)
OTOOL_BINARY=$(xcrun --find otool)
VTOOL_BINARY=$(xcrun --find vtool)
STRIP_BINARY=$(xcrun --find strip)
BUILD_JOBS=${WEBP_BUILD_JOBS:-$(sysctl -n hw.logicalcpu 2>/dev/null || echo 4)}

mkdir -p "$ARCHIVE_DIR" "$STAGE_DIR/bin" "$STAGE_DIR/licenses"

download_and_verify() {
    local url=$1
    local destination=$2
    local expected_sha=$3

    curl -fsSL \
        --retry 5 \
        --retry-delay 2 \
        --proto '=https' \
        --tlsv1.2 \
        -o "$destination" \
        "$url"
    printf '%s  %s\n' "$expected_sha" "$destination" | shasum -a 256 -c -
}

run_logged() {
    local description=$1
    local log=$2
    shift 2

    echo "$description"
    if ! "$@" >"$log" 2>&1; then
        tail -n 200 "$log" >&2
        return 1
    fi
}

download_and_verify \
    "$LIBWEBP_URL" \
    "$ARCHIVE_DIR/libwebp.tar.gz" \
    "$LIBWEBP_SHA256"
download_and_verify \
    "$LIBPNG_URL" \
    "$ARCHIVE_DIR/libpng.tar.gz" \
    "$LIBPNG_SHA256"

build_architecture() {
    local arch=$1
    local arch_dir="$WORK_DIR/$arch"
    local prefix="$arch_dir/prefix"
    local host_triple
    local arch_flags="-arch $arch -isysroot $SDKROOT -mmacosx-version-min=$MACOS_DEPLOYMENT_TARGET"

    case "$arch" in
        arm64) host_triple="aarch64-apple-darwin" ;;
        x86_64) host_triple="x86_64-apple-darwin" ;;
        *)
            printf 'Unsupported architecture: %s\n' "$arch" >&2
            exit 1
            ;;
    esac

    mkdir -p "$arch_dir/source" "$prefix/bin" "$prefix/include" "$prefix/lib"
    tar -xzf "$ARCHIVE_DIR/libpng.tar.gz" -C "$arch_dir/source"
    tar -xzf "$ARCHIVE_DIR/libwebp.tar.gz" -C "$arch_dir/source"

    local libpng_src="$arch_dir/source/libpng-${LIBPNG_VERSION}"
    local libwebp_src="$arch_dir/source/libwebp-${LIBWEBP_VERSION}"

    run_logged \
        "Building static libpng ${LIBPNG_VERSION} for ${arch}" \
        "$arch_dir/libpng.log" \
        /bin/bash -c '
            set -euo pipefail
            cd "$1"
            env \
                PATH="/usr/bin:/bin" \
                SDKROOT="$SDKROOT" \
                CC="$2" \
                AR="$3" \
                RANLIB="$4" \
                CPPFLAGS="-isysroot $SDKROOT" \
                CFLAGS="$5 -O3" \
                LDFLAGS="$5" \
                MACOSX_DEPLOYMENT_TARGET="$6" \
                ./configure \
                    --host="$7" \
                    --disable-dependency-tracking \
                    --disable-shared \
                    --enable-static \
                    --prefix="$8"
            /usr/bin/make -j"$9" libpng16.la
            cp .libs/libpng16.a "$8/lib/libpng16.a"
            cp .libs/libpng16.a "$8/lib/libpng.a"
            cp png.h pngconf.h pnglibconf.h "$8/include/"
            "$4" "$8/lib/libpng16.a" "$8/lib/libpng.a"
        ' _ \
        "$libpng_src" \
        "$CLANG_BINARY" \
        "$AR_BINARY" \
        "$RANLIB_BINARY" \
        "$arch_flags" \
        "$MACOS_DEPLOYMENT_TARGET" \
        "$host_triple" \
        "$prefix" \
        "$BUILD_JOBS"

    "$LIPO_BINARY" "$prefix/lib/libpng16.a" -verify_arch "$arch"

    # Dedicated libpng-config wrapper pointing strictly at our static per-slice
    # libpng + macOS system libz so configure never discovers Homebrew/local libs.
    local png_config="$prefix/bin/lithe-libpng-config"
    cat >"$png_config" <<EOF
#!/bin/sh
for arg in "\$@"; do
    case "\$arg" in
        --cflags|--I_opts)
            printf '%s\n' "-I${prefix}/include"
            exit 0
            ;;
        --ldflags|--libs)
            printf '%s\n' "-L${prefix}/lib -lpng16 -lz"
            exit 0
            ;;
        --version)
            printf '%s\n' "${LIBPNG_VERSION}"
            exit 0
            ;;
    esac
done
exit 1
EOF
    chmod 0755 "$png_config"

    run_logged \
        "Building static libwebp ${LIBWEBP_VERSION} (cwebp) for ${arch}" \
        "$arch_dir/libwebp.log" \
        /bin/bash -c '
            set -euo pipefail
            cd "$1"
            env \
                PATH="/usr/bin:/bin" \
                SDKROOT="$SDKROOT" \
                CC="$2" \
                AR="$3" \
                RANLIB="$4" \
                CPPFLAGS="-isysroot $SDKROOT" \
                CFLAGS="$5 -O3" \
                LDFLAGS="$5" \
                MACOSX_DEPLOYMENT_TARGET="$6" \
                LIBPNG_CONFIG="$9" \
                ./configure \
                    --host="$7" \
                    --disable-dependency-tracking \
                    --disable-shared \
                    --enable-static \
                    --enable-libwebpmux \
                    --enable-libwebpdemux \
                    --enable-png \
                    --disable-jpeg \
                    --disable-tiff \
                    --disable-gif \
                    --disable-wic \
                    --disable-gl \
                    --disable-sdl
            grep -q "^#define WEBP_HAVE_PNG 1$" src/webp/config.h
            /usr/bin/make -j"${10}" -C sharpyuv
            /usr/bin/make -j"${10}" -C src
            /usr/bin/make -j"${10}" -C imageio
            /usr/bin/make -j"${10}" -C examples cwebp
        ' _ \
        "$libwebp_src" \
        "$CLANG_BINARY" \
        "$AR_BINARY" \
        "$RANLIB_BINARY" \
        "$arch_flags" \
        "$MACOS_DEPLOYMENT_TARGET" \
        "$host_triple" \
        "$prefix" \
        "$png_config" \
        "$BUILD_JOBS"

    if [[ ! -x "$libwebp_src/examples/cwebp" ]]; then
        printf 'cwebp build did not produce an executable for %s.\n' "$arch" >&2
        exit 1
    fi

    cp "$libwebp_src/examples/cwebp" "$arch_dir/cwebp"
    "$STRIP_BINARY" -S -x "$arch_dir/cwebp"
    "$LIPO_BINARY" "$arch_dir/cwebp" -verify_arch "$arch"
}

build_architecture arm64
build_architecture x86_64

UNIVERSAL_BINARY="$STAGE_DIR/bin/cwebp"
"$LIPO_BINARY" -create \
    "$WORK_DIR/arm64/cwebp" \
    "$WORK_DIR/x86_64/cwebp" \
    -output "$UNIVERSAL_BINARY"
chmod 0755 "$UNIVERSAL_BINARY"
codesign --force --sign - "$UNIVERSAL_BINARY"

"$LIPO_BINARY" "$UNIVERSAL_BINARY" -verify_arch arm64
"$LIPO_BINARY" "$UNIVERSAL_BINARY" -verify_arch x86_64

BUILD_INFO=$("$VTOOL_BINARY" -show-build "$UNIVERSAL_BINARY")
if [[ $(printf '%s\n' "$BUILD_INFO" | grep -c "minos ${MACOS_DEPLOYMENT_TARGET}") -ne 2 ]]; then
    echo "Both slices must target macOS ${MACOS_DEPLOYMENT_TARGET}." >&2
    printf '%s\n' "$BUILD_INFO" >&2
    exit 1
fi

for arch in arm64 x86_64; do
    minos=$("$OTOOL_BINARY" -l -arch "$arch" "$UNIVERSAL_BINARY" | \
        awk '/cmd LC_BUILD_VERSION/{found=1; next} found && $1=="minos"{print $2; exit}')
    uuid=$("$OTOOL_BINARY" -l -arch "$arch" "$UNIVERSAL_BINARY" | \
        awk '/cmd LC_UUID/{found=1; next} found && $1=="uuid"{print $2; exit}')
    if [[ "$minos" != "$MACOS_DEPLOYMENT_TARGET" || -z "$uuid" ]]; then
        printf 'Invalid %s Mach-O metadata: minos=%s uuid=%s\n' "$arch" "$minos" "$uuid" >&2
        exit 1
    fi

    while IFS= read -r dependency; do
        [[ -z "$dependency" ]] && continue
        case "$dependency" in
            /usr/lib/*|/System/Library/*) ;;
            *)
                printf 'Unexpected non-system dependency in %s slice: %s\n' "$arch" "$dependency" >&2
                exit 1
                ;;
        esac
    done < <("$OTOOL_BINARY" -arch "$arch" -L "$UNIVERSAL_BINARY" | sed -n '2,$p' | awk '{print $1}')
done

codesign --verify --strict "$UNIVERSAL_BINARY"

# Generate smoke test inputs:
# 1. Binary PPM (P6) 16x16
# 2. RGBA PNG 16x16 with real transparency + embedded Display P3 ICC profile
SMOKE_DIR="$WORK_DIR/smoke"
mkdir -p "$SMOKE_DIR"

python3 - "$SMOKE_DIR" <<'PY'
import os
import struct
import sys
import zlib

smoke_dir = sys.argv[1]
w, h = 16, 16

# 1. Binary PPM
ppm = bytearray(f"P6\n{w} {h}\n255\n".encode("ascii"))
for y in range(h):
    for x in range(w):
        ppm.extend(((x * 16) % 256, (y * 16) % 256, ((x + y) * 8) % 256))
with open(os.path.join(smoke_dir, "input.ppm"), "wb") as f:
    f.write(ppm)

# 2. RGBA PNG with alpha gradient + Display P3 ICC profile
icc_path = "/System/Library/ColorSync/Profiles/Display P3.icc"
with open(icc_path, "rb") as f:
    icc_bytes = f.read()

def png_chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

raw = bytearray()
for y in range(h):
    raw.append(0)
    for x in range(w):
        alpha = 0 if x < 4 else (128 if x < 8 else 255)
        raw.extend(((x * 16) % 256, (y * 16) % 256, 200, alpha))

ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
iccp = b"Display P3\x00\x00" + zlib.compress(icc_bytes)
png = (
    b"\x89PNG\r\n\x1a\n"
    + png_chunk(b"IHDR", ihdr)
    + png_chunk(b"iCCP", iccp)
    + png_chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    + png_chunk(b"IEND", b"")
)
with open(os.path.join(smoke_dir, "alpha_p3.png"), "wb") as f:
    f.write(png)
PY

verify_slice() {
    local arch_name=$1

    if ! /usr/bin/arch -"$arch_name" /usr/bin/true >/dev/null 2>&1; then
        echo "Skipping ${arch_name} execution because this Mac cannot run that slice."
        return
    fi

    local slice_version
    slice_version=$(/usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -version | head -n 1)
    if [[ "$slice_version" != "$LIBWEBP_VERSION" ]]; then
        printf 'Unexpected %s cwebp version: %s\n' "$arch_name" "$slice_version" >&2
        exit 1
    fi

    local ppm_lossy="$SMOKE_DIR/ppm-lossy-${arch_name}.webp"
    local ppm_lossless="$SMOKE_DIR/ppm-lossless-${arch_name}.webp"
    local png_lossy="$SMOKE_DIR/png-lossy-${arch_name}.webp"
    local png_lossless="$SMOKE_DIR/png-lossless-${arch_name}.webp"
    local webp_reencode="$SMOKE_DIR/webp-reencode-${arch_name}.webp"

    /usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -quiet -q 80 -m 6 \
        "$SMOKE_DIR/input.ppm" -o "$ppm_lossy"
    /usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -quiet -lossless -z 6 \
        "$SMOKE_DIR/input.ppm" -o "$ppm_lossless"
    /usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -quiet -q 80 -m 6 -metadata icc \
        "$SMOKE_DIR/alpha_p3.png" -o "$png_lossy"
    /usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -quiet -lossless -z 6 -metadata icc \
        "$SMOKE_DIR/alpha_p3.png" -o "$png_lossless"
    /usr/bin/arch -"$arch_name" "$UNIVERSAL_BINARY" -quiet -q 75 -m 4 -metadata icc \
        "$png_lossless" -o "$webp_reencode"

    python3 - "$ppm_lossy" "$ppm_lossless" "$png_lossy" "$png_lossless" "$webp_reencode" <<'PY'
import struct
import subprocess
import sys

def inspect_webp_chunks(path):
    with open(path, "rb") as f:
        data = f.read()
    assert len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP", f"Not WebP: {path}"
    pos = 12
    chunks = {}
    while pos + 8 <= len(data):
        fourcc = data[pos:pos + 4]
        size = struct.unpack("<I", data[pos + 4:pos + 8])[0]
        payload = data[pos + 8:pos + 8 + size]
        chunks[fourcc] = payload
        pos += 8 + size + (size & 1)
    return chunks

def check_sips(path, expect_alpha, expect_p3):
    out = subprocess.check_output(
        ["sips", "-g", "format", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", "-g", "profile", path],
        text=True,
    )
    assert "format: webp" in out, out
    assert "pixelWidth: 16" in out, out
    assert "pixelHeight: 16" in out, out
    if expect_alpha:
        assert "hasAlpha: yes" in out, out
    if expect_p3:
        assert "Display P3" in out, out

ppm_lossy, ppm_lossless, png_lossy, png_lossless, webp_reencode = sys.argv[1:6]

for p in (ppm_lossy, ppm_lossless):
    chunks = inspect_webp_chunks(p)
    assert b"VP8 " in chunks or b"VP8L" in chunks, (p, list(chunks))
    check_sips(p, expect_alpha=False, expect_p3=False)

for p in (png_lossy, png_lossless, webp_reencode):
    chunks = inspect_webp_chunks(p)
    assert b"VP8X" in chunks and b"ICCP" in chunks, (p, list(chunks))
    vp8x_flags = chunks[b"VP8X"][0]
    assert vp8x_flags & 0x20, f"VP8X missing ICCP flag in {p}: {vp8x_flags:#x}"
    assert vp8x_flags & 0x10, f"VP8X missing Alpha flag in {p}: {vp8x_flags:#x}"
    assert len(chunks[b"ICCP"]) > 100, f"ICCP chunk unexpectedly small in {p}"
    check_sips(p, expect_alpha=True, expect_p3=True)
PY
}

verify_slice arm64
verify_slice x86_64

cp "$WORK_DIR/arm64/source/libwebp-${LIBWEBP_VERSION}/COPYING" \
    "$STAGE_DIR/licenses/libwebp-COPYING.txt"
cp "$WORK_DIR/arm64/source/libwebp-${LIBWEBP_VERSION}/PATENTS" \
    "$STAGE_DIR/licenses/libwebp-PATENTS.txt"
cp "$WORK_DIR/arm64/source/libpng-${LIBPNG_VERSION}/LICENSE" \
    "$STAGE_DIR/licenses/libwebp-libpng-LICENSE.txt"

mkdir -p "$SCRIPT_DIR/Vendor/bin" "$SCRIPT_DIR/Vendor/licenses"
/usr/bin/install -m 0755 "$UNIVERSAL_BINARY" "$SCRIPT_DIR/Vendor/bin/cwebp"
/usr/bin/install -m 0644 "$STAGE_DIR/licenses/libwebp-COPYING.txt" "$SCRIPT_DIR/Vendor/licenses/libwebp-COPYING.txt"
/usr/bin/install -m 0644 "$STAGE_DIR/licenses/libwebp-PATENTS.txt" "$SCRIPT_DIR/Vendor/licenses/libwebp-PATENTS.txt"
/usr/bin/install -m 0644 "$STAGE_DIR/licenses/libwebp-libpng-LICENSE.txt" "$SCRIPT_DIR/Vendor/licenses/libwebp-libpng-LICENSE.txt"

file "$SCRIPT_DIR/Vendor/bin/cwebp"
"$LIPO_BINARY" -info "$SCRIPT_DIR/Vendor/bin/cwebp"
"$OTOOL_BINARY" -arch arm64 -L "$SCRIPT_DIR/Vendor/bin/cwebp"
"$OTOOL_BINARY" -arch x86_64 -L "$SCRIPT_DIR/Vendor/bin/cwebp"
"$VTOOL_BINARY" -show-build "$SCRIPT_DIR/Vendor/bin/cwebp"
shasum -a 256 "$SCRIPT_DIR/Vendor/bin/cwebp"
echo "Verified libwebp ${LIBWEBP_VERSION} (with static libpng ${LIBPNG_VERSION}) and rebuilt Vendor/bin/cwebp."
