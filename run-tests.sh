#!/bin/bash
set -euo pipefail

REQUIRED_TOOLS=(
    oxipng
    pngquant
    cjpegli
    jpegtran
    cwebp
)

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
    if [[ ! -s "$executable" || ! -x "$executable" ]]; then
        echo "缺少必需工具或工具不可执行: $executable" >&2
        exit 1
    fi
    lipo "$executable" -verify_arch arm64
    lipo "$executable" -verify_arch x86_64
    verify_system_dependencies "$executable"
}

verify_image() {
    local image=$1
    local expected_format=$2
    local metadata

    [[ -s "$image" ]]
    metadata=$(sips -g format -g pixelWidth -g pixelHeight "$image")
    grep -Fq "format: $expected_format" <<< "$metadata"
    grep -Fq "pixelWidth: 4" <<< "$metadata"
    grep -Fq "pixelHeight: 4" <<< "$metadata"
}

mkdir -p .build/tests

swiftc -parse-as-library \
    Localization.swift \
    LitheModels.swift \
    FileLifecycle.swift \
    ToolRunner.swift \
    CompressionEngine.swift \
    FinderExtensionManager.swift \
    AppUpdateModels.swift \
    AppUpdateService.swift \
    ImportantUpdateWindowController.swift \
    FeedbackSupport.swift \
    SwissOpticsTheme.swift \
    HeadlessCompression.swift \
    LitheMCPServer.swift \
    SessionModel.swift \
    CompressionAnimationState.swift \
    SystemActions.swift \
    InspectorUI.swift \
    SettingsView.swift \
    Tests/CoreTests.swift \
    -F Vendor/Sparkle \
    -framework Accelerate \
    -framework AppKit \
    -framework SwiftUI \
    -framework FinderSync \
    -framework Sparkle \
    -framework CryptoKit \
    -framework CoreImage \
    -framework ImageIO \
    -framework UniformTypeIdentifiers \
    -lz \
    -Xlinker -rpath -Xlinker "$(pwd -P)/Vendor/Sparkle" \
    -o .build/tests/CoreTests

.build/tests/CoreTests

swiftc \
    -O \
    Localization.swift \
    LitheModels.swift \
    FileLifecycle.swift \
    ToolRunner.swift \
    CompressionEngine.swift \
    HeadlessCompression.swift \
    LitheMCPServer.swift \
    LitheCLI.swift \
    -framework Accelerate \
    -framework Foundation \
    -framework CoreGraphics \
    -framework CoreImage \
    -framework ImageIO \
    -framework UniformTypeIdentifiers \
    -framework CryptoKit \
    -lz \
    -o .build/tests/lithe

ui_deps=$(otool -L .build/tests/lithe | grep -E '/(AppKit|SwiftUI|MetalKit|FinderSync|Sparkle)\.framework/' || true)
if [[ -n "$ui_deps" ]]; then
    echo "CLI 测试二进制不应链接 UI 框架: $ui_deps" >&2
    exit 1
fi

for tool in "${REQUIRED_TOOLS[@]}"; do
    verify_tool_binary "Vendor/bin/$tool"
done

[[ "$(Vendor/bin/oxipng --version)" == "oxipng 10.2.0" ]]
[[ "$(Vendor/bin/pngquant --version)" == "3.0.3" ]]
cjpegli_help=$(Vendor/bin/cjpegli -h 2>&1)
grep -Fq "Usage:" <<< "$cjpegli_help"
grep -Fq "PNG" <<< "$cjpegli_help"
jpegtran_version=$(Vendor/bin/jpegtran -version 2>&1)
grep -Fq "libjpeg-turbo version 3.2.0" <<< "$jpegtran_version"
[[ "$(Vendor/bin/cwebp -version | head -n 1)" == "1.6.0" ]]

SMOKE_DIR=$(mktemp -d /tmp/lithe-tool-smoke.XXXXXX)
cleanup() {
    case "$SMOKE_DIR" in
        /tmp/lithe-tool-smoke.*) /bin/rm -rf -- "$SMOKE_DIR" ;;
        *) echo "拒绝删除异常测试目录: $SMOKE_DIR" >&2 ;;
    esac
}
trap cleanup EXIT
printf 'P6\n4 4\n255\n' > "$SMOKE_DIR/input.ppm"
printf '\377\000\000\000\377\000\000\000\377\377\377\377\000\000\000\377\377\000\000\377\377\377\000\377\100\200\300\300\200\100\040\100\140\140\100\040\012\024\036\050\062\074\106\120\132\144\156\170' >> "$SMOKE_DIR/input.ppm"
sips -s format png "$SMOKE_DIR/input.ppm" --out "$SMOKE_DIR/input.png" >/dev/null

cp "$SMOKE_DIR/input.png" "$SMOKE_DIR/oxipng.png"
Vendor/bin/oxipng -o 1 --strip safe "$SMOKE_DIR/oxipng.png" >/dev/null
Vendor/bin/pngquant --force --quality 70-95 --output "$SMOKE_DIR/pngquant.png" "$SMOKE_DIR/input.png"
Vendor/bin/cjpegli "$SMOKE_DIR/input.png" "$SMOKE_DIR/cjpegli.jpg" --quality=90
Vendor/bin/jpegtran -copy none -optimize -progressive -outfile "$SMOKE_DIR/jpegtran.jpg" "$SMOKE_DIR/cjpegli.jpg"
Vendor/bin/cwebp -quiet -q 80 -m 6 "$SMOKE_DIR/input.ppm" -o "$SMOKE_DIR/cwebp-ppm.webp"
Vendor/bin/cwebp -quiet -lossless -z 6 "$SMOKE_DIR/input.png" -o "$SMOKE_DIR/cwebp-png.webp"

verify_image "$SMOKE_DIR/oxipng.png" png
verify_image "$SMOKE_DIR/pngquant.png" png
verify_image "$SMOKE_DIR/cjpegli.jpg" jpeg
verify_image "$SMOKE_DIR/jpegtran.jpg" jpeg
verify_image "$SMOKE_DIR/cwebp-ppm.webp" webp
verify_image "$SMOKE_DIR/cwebp-png.webp" webp

python3 - "$SMOKE_DIR" <<'PY'
import os
import struct
import subprocess
import sys
import zlib

smoke_dir = sys.argv[1]
w, h = 4, 4
with open("/System/Library/ColorSync/Profiles/Display P3.icc", "rb") as f:
    icc_bytes = f.read()

def png_chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

raw = bytearray()
for y in range(h):
    raw.append(0)
    for x in range(w):
        alpha = 0 if x == 0 else (128 if x == 1 else 255)
        raw.extend((x * 60, y * 60, 200, alpha))

ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
iccp = b"Display P3\x00\x00" + zlib.compress(icc_bytes)
png = (
    b"\x89PNG\r\n\x1a\n"
    + png_chunk(b"IHDR", ihdr)
    + png_chunk(b"iCCP", iccp)
    + png_chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    + png_chunk(b"IEND", b"")
)
alpha_p3_png = os.path.join(smoke_dir, "alpha_p3.png")
with open(alpha_p3_png, "wb") as f:
    f.write(png)

for name, args in (
    ("cwebp-alpha-lossy.webp", ["-quiet", "-q", "80", "-m", "6", "-metadata", "icc"]),
    ("cwebp-alpha-lossless.webp", ["-quiet", "-lossless", "-z", "6", "-metadata", "icc"]),
):
    out_path = os.path.join(smoke_dir, name)
    subprocess.run(["Vendor/bin/cwebp", *args, alpha_p3_png, "-o", out_path], check=True)
    with open(out_path, "rb") as f:
        data = f.read()
    assert len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP", name
    pos = 12
    chunks = {}
    while pos + 8 <= len(data):
        fourcc = data[pos:pos + 4]
        size = struct.unpack("<I", data[pos + 4:pos + 8])[0]
        chunks[fourcc] = data[pos + 8:pos + 8 + size]
        pos += 8 + size + (size & 1)
    assert b"VP8X" in chunks and b"ICCP" in chunks, (name, list(chunks))
    vp8x_flags = chunks[b"VP8X"][0]
    assert (vp8x_flags & 0x30) == 0x30, f"{name}: VP8X flags missing ICCP/Alpha: {vp8x_flags:#x}"
    meta = subprocess.check_output(
        ["sips", "-g", "format", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", "-g", "profile", out_path],
        text=True,
    )
    assert "format: webp" in meta and "pixelWidth: 4" in meta and "pixelHeight: 4" in meta, meta
    assert "hasAlpha: yes" in meta and "Display P3" in meta, meta
PY

CLI_BIN="$(pwd -P)/.build/tests/lithe"
TOOLS_DIR="$(pwd -P)/Vendor/bin"
CLI_SESSION_ROOT="$(getconf DARWIN_USER_TEMP_DIR)com.lithe.cli"

LITHE_TOOLS_DIR="$TOOLS_DIR" python3 - "$CLI_BIN" "$SMOKE_DIR" "$CLI_SESSION_ROOT" <<'PY'
import hashlib
import json
import os
import subprocess
import sys

cli_bin, smoke_dir, session_root = sys.argv[1], sys.argv[2], sys.argv[3]

def list_sessions():
    if not os.path.isdir(session_root):
        return set()
    return {name for name in os.listdir(session_root) if name.startswith("session-")}

def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()

def make_png(path, width, height, transparent):
    import struct, zlib
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            alpha = int((x * 255) / (width // 4)) if (transparent and x < width // 4) else 255
            r = (x * alpha) // width
            g = (y * alpha) // height
            b = (((x ^ y) & 0xFF) * alpha) // 255
            raw.extend((r, g, b, alpha))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 1)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)

before_sessions = list_sessions()

opaque_png = os.path.join(smoke_dir, "opaque.png")
alpha_png = os.path.join(smoke_dir, "alpha.png")
make_png(opaque_png, 512, 384, transparent=False)
make_png(alpha_png, 512, 384, transparent=True)
opaque_hash = sha256(opaque_png)
alpha_hash = sha256(alpha_png)

# 1. version --json
proc = subprocess.run([cli_bin, "version", "--json"], capture_output=True, text=True, check=True)
version_report = json.loads(proc.stdout)
assert version_report["schemaVersion"] == 1, version_report
assert version_report["allToolsAvailable"] is True, version_report
assert len(version_report["tools"]) == 5 and all(t["available"] for t in version_report["tools"]), version_report

# 2. inspect --json
proc = subprocess.run([cli_bin, "inspect", opaque_png, alpha_png, "--json"], capture_output=True, text=True, check=True)
inspect_report = json.loads(proc.stdout)
assert inspect_report["schemaVersion"] == 1, inspect_report
items = {os.path.basename(i["path"]): i for i in inspect_report["items"]}
assert items["opaque.png"]["hasTransparency"] is False, items["opaque.png"]
assert items["opaque.png"]["pixelSize"] == {"width": 512, "height": 384}, items["opaque.png"]
assert items["alpha.png"]["hasTransparency"] is True, items["alpha.png"]
assert items["alpha.png"]["pixelSize"] == {"width": 512, "height": 384}, items["alpha.png"]

# 3. compress --json (single)
proc = subprocess.run([cli_bin, "compress", opaque_png, "--json"], capture_output=True, text=True, check=True)
single_report = json.loads(proc.stdout)
assert single_report["schemaVersion"] == 1, single_report
assert single_report["summary"]["total"] == 1 and single_report["summary"]["failed"] == 0, single_report
single_out = single_report["results"][0]["outputPath"]
assert single_out and os.path.isfile(single_out) and single_out != opaque_png, single_report
assert sha256(opaque_png) == opaque_hash, "original opaque.png modified"

# 4. compress --json (batch)
proc = subprocess.run([cli_bin, "compress", opaque_png, alpha_png, "--json"], capture_output=True, text=True, check=True)
batch_report = json.loads(proc.stdout)
assert batch_report["summary"]["total"] == 2 and batch_report["summary"]["failed"] == 0, batch_report
for res in batch_report["results"]:
    assert res["status"] == "compressed", res
    assert res["outputPath"] and os.path.isfile(res["outputPath"]), res
    assert res["outputPath"] not in (opaque_png, alpha_png), res
assert sha256(opaque_png) == opaque_hash and sha256(alpha_png) == alpha_hash, "originals modified"

# 4b. multi-format CLI smoke: BMP (needs_format_conversion vs --auto-webp), WebP, HEIC, TIFF, HDR --strip-hdr
bmp_img = os.path.join(smoke_dir, "sample.bmp")
tiff_img = os.path.join(smoke_dir, "sample.tiff")
heic_img = os.path.join(smoke_dir, "sample.heic")
webp_img = os.path.join(smoke_dir, "sample.webp")
subprocess.run(["sips", "-s", "format", "bmp", opaque_png, "--out", bmp_img], check=True, stdout=subprocess.DEVNULL)
subprocess.run(["sips", "-s", "format", "tiff", opaque_png, "--out", tiff_img], check=True, stdout=subprocess.DEVNULL)
subprocess.run(["sips", "-s", "format", "heic", "-s", "formatOptions", "98", opaque_png, "--out", heic_img], check=True, stdout=subprocess.DEVNULL)
subprocess.run([os.path.join(os.environ["LITHE_TOOLS_DIR"], "cwebp"), "-quiet", "-q", "100", opaque_png, "-o", webp_img], check=True)

proc = subprocess.run([cli_bin, "compress", bmp_img, "--out-dir", os.path.join(smoke_dir, "bmp-default"), "--json"], capture_output=True, text=True, check=True)
bmp_default = json.loads(proc.stdout)
assert bmp_default["summary"]["needsFormatConversion"] == 1 and bmp_default["results"][0]["status"] == "needs_format_conversion", bmp_default

proc = subprocess.run([cli_bin, "compress", bmp_img, "--auto-webp", "--out-dir", os.path.join(smoke_dir, "bmp-webp"), "--json"], capture_output=True, text=True, check=True)
bmp_webp = json.loads(proc.stdout)
assert bmp_webp["summary"]["compressed"] == 1 and bmp_webp["results"][0]["outputFormat"] == "webp", bmp_webp

proc = subprocess.run([cli_bin, "compress", webp_img, heic_img, tiff_img, "--out-dir", os.path.join(smoke_dir, "multi-out"), "--json"], capture_output=True, text=True, check=True)
multi_report = json.loads(proc.stdout)
assert multi_report["summary"]["failed"] == 0 and multi_report["summary"]["compressed"] == 3, multi_report

# --strip-hdr flag smoke on JPEG
jpg_img = os.path.join(smoke_dir, "sample.jpg")
subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "98", opaque_png, "--out", jpg_img], check=True, stdout=subprocess.DEVNULL)
proc = subprocess.run([cli_bin, "compress", jpg_img, "--strip-hdr", "--out-dir", os.path.join(smoke_dir, "hdr-strip"), "--json"], capture_output=True, text=True, check=True)
strip_report = json.loads(proc.stdout)
assert strip_report["summary"]["failed"] == 0 and strip_report["results"][0]["preservesHDRGainMap"] is False, strip_report

# 5. mcp stdio round-trip
mcp_requests = [
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "smoke", "version": "1.0"}}},
    {"jsonrpc": "2.0", "method": "notifications/initialized"},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "inspect_images", "arguments": {"paths": [opaque_png, alpha_png]}}},
    {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "compress_images", "arguments": {"paths": [opaque_png, alpha_png], "outputDir": os.path.join(smoke_dir, "mcp-out")}}},
]
stdin_payload = "".join(json.dumps(req) + "\n" for req in mcp_requests)
mcp_proc = subprocess.run([cli_bin, "mcp"], input=stdin_payload, capture_output=True, text=True)
assert mcp_proc.returncode == 0, f"mcp exit={mcp_proc.returncode} stderr={mcp_proc.stderr}"
raw_lines = mcp_proc.stdout.splitlines()
assert len(raw_lines) == 4, f"expected 4 JSON-RPC responses, got {len(raw_lines)}: {mcp_proc.stdout!r}"
responses = {}
for line in raw_lines:
    parsed = json.loads(line)
    assert parsed.get("jsonrpc") == "2.0" and "error" not in parsed, parsed
    responses[parsed["id"]] = parsed["result"]
assert responses[1]["protocolVersion"] == "2024-11-05", responses[1]
tool_names = [t["name"] for t in responses[2]["tools"]]
assert tool_names == ["compress_images", "inspect_images"], tool_names
assert responses[3]["isError"] is False, responses[3]
assert len(responses[3]["structuredContent"]["items"]) == 2, responses[3]
assert responses[4]["isError"] is False, responses[4]
assert responses[4]["structuredContent"]["summary"]["failed"] == 0, responses[4]
assert responses[4]["structuredContent"]["summary"]["compressed"] == 2, responses[4]
for res in responses[4]["structuredContent"]["results"]:
    assert os.path.isfile(res["outputPath"]), res
assert sha256(opaque_png) == opaque_hash and sha256(alpha_png) == alpha_hash, "originals modified by mcp"

# 6. bare PATH symlink resolution from a different cwd without LITHE_TOOLS_DIR
import plistlib
import shutil

fake_contents = os.path.join(smoke_dir, "Fake.app", "Contents")
fake_helpers = os.path.join(fake_contents, "Helpers")
fake_resources = os.path.join(fake_contents, "Resources")
fake_ai = os.path.join(fake_resources, "AI")
path_bin = os.path.join(smoke_dir, "bin")
other_cwd = os.path.join(smoke_dir, "other-cwd")
path_out_dir = os.path.join(smoke_dir, "path-out")
for d in (fake_helpers, fake_ai, path_bin, other_cwd, path_out_dir):
    os.makedirs(d, exist_ok=True)
fake_lithe = os.path.join(fake_helpers, "lithe")
shutil.copy2(cli_bin, fake_lithe)
os.chmod(fake_lithe, 0o755)
tools_dir = os.environ["LITHE_TOOLS_DIR"]
fake_tools = os.path.join(fake_resources, "Tools")
os.symlink(tools_dir, fake_tools)
ai_setup = os.path.join(fake_ai, "ai-setup.md")
skill_md = os.path.join(fake_ai, "SKILL.md")
with open(ai_setup, "w") as f:
    f.write("# setup\n")
with open(skill_md, "w") as f:
    f.write("# skill\n")
with open(os.path.join(fake_contents, "Info.plist"), "wb") as f:
    plistlib.dump({"CFBundleShortVersionString": "9.9.9"}, f)
os.symlink(fake_lithe, os.path.join(path_bin, "lithe"))

clean_env = {k: v for k, v in os.environ.items() if k != "LITHE_TOOLS_DIR"}
clean_env["PATH"] = path_bin + os.pathsep + clean_env.get("PATH", "")

proc = subprocess.run(["lithe", "version", "--json"], cwd=other_cwd, env=clean_env, capture_output=True, text=True)
assert proc.returncode == 0, f"bare PATH version failed exit={proc.returncode} stdout={proc.stdout} stderr={proc.stderr}"
path_version = json.loads(proc.stdout)
assert path_version["allToolsAvailable"] is True, path_version
assert path_version["version"] == "9.9.9", path_version
assert os.path.samefile(path_version["executablePath"], fake_lithe) and path_version["executablePath"].endswith("/Fake.app/Contents/Helpers/lithe"), path_version
assert os.path.samefile(path_version["toolsDirectory"], fake_tools) and path_version["toolsDirectory"].endswith("/Fake.app/Contents/Resources/Tools"), path_version
assert os.path.samefile(path_version["aiSetupPath"], ai_setup) and path_version["aiSetupPath"].endswith("/Fake.app/Contents/Resources/AI/ai-setup.md"), path_version
assert os.path.samefile(path_version["skillPath"], skill_md) and path_version["skillPath"].endswith("/Fake.app/Contents/Resources/AI/SKILL.md"), path_version

proc = subprocess.run(["lithe", "compress", opaque_png, "--out-dir", path_out_dir, "--json"], cwd=other_cwd, env=clean_env, capture_output=True, text=True)
assert proc.returncode == 0, f"bare PATH compress failed exit={proc.returncode} stdout={proc.stdout} stderr={proc.stderr}"
path_compress = json.loads(proc.stdout)
assert path_compress["summary"]["failed"] == 0 and path_compress["summary"]["compressed"] == 1, path_compress
assert os.path.isfile(path_compress["results"][0]["outputPath"]), path_compress

# 7. missing/broken tools returns exit code 1 with full JSON diagnostics
standalone_dir = os.path.join(smoke_dir, "standalone")
os.makedirs(standalone_dir, exist_ok=True)
standalone_lithe = os.path.join(standalone_dir, "lithe")
shutil.copy2(cli_bin, standalone_lithe)
os.chmod(standalone_lithe, 0o755)
broken_env = {k: v for k, v in os.environ.items() if k != "LITHE_TOOLS_DIR"}
proc = subprocess.run([standalone_lithe, "version", "--json"], cwd=other_cwd, env=broken_env, capture_output=True, text=True)
assert proc.returncode == 1, f"expected exit 1 for standalone missing tools, got {proc.returncode}: {proc.stdout}"
broken_report = json.loads(proc.stdout)
assert broken_report["allToolsAvailable"] is False, broken_report
assert all(not t["available"] for t in broken_report["tools"]), broken_report

empty_tools_dir = os.path.join(smoke_dir, "empty-tools")
os.makedirs(empty_tools_dir, exist_ok=True)
empty_env = dict(clean_env)
empty_env["LITHE_TOOLS_DIR"] = empty_tools_dir
proc = subprocess.run(["lithe", "version", "--json"], cwd=other_cwd, env=empty_env, capture_output=True, text=True)
assert proc.returncode == 1, f"expected exit 1 for empty LITHE_TOOLS_DIR, got {proc.returncode}: {proc.stdout}"
empty_report = json.loads(proc.stdout)
assert empty_report["allToolsAvailable"] is False, empty_report

after_sessions = list_sessions()
leaked = after_sessions - before_sessions
assert not leaked, f"leaked CLI temp session dirs: {leaked}"
print("CLI & MCP smoke: PASS")
PY
echo "All Lithe tests passed"
