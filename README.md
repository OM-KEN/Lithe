# Lithe

[简体中文](README.zh-CN.md)

Lithe is a lightweight image compressor for macOS. It automatically compresses static JPG, PNG, WebP, HEIC, AVIF, TIFF, and BMP files, while keeping detailed comparison tools available when you need them.

[Download Lithe 1.6.0](https://github.com/OM-KEN/Lithe/releases/download/v1.6.0/Lithe-1.6.0.dmg) · Requires macOS 14 or later

## Features

- Compress static JPG, PNG, WebP, HEIC/HEIF, AVIF, TIFF, and BMP files (safely skipping animated/multi-frame images and 16-bit/CMYK TIFFs).
- Preserve HDR Gain Maps on HDR JPEG and HDR HEIC by default, or strip HDR in Settings or the Inspector (with live EDR preview) for smaller files.
- Configurable automatic format conversion in **Settings → General** (auto-convert opaque PNG to JPEG, optional auto-convert traditional formats to WebP), plus on-demand WebP conversion in the Inspector for any format.
- Inspect images with synchronized zooming and panning.
- Fine-tune JPEG, WebP, HEIC, and AVIF quality with three presets or a 10-level control.
- For PNG, prepare up to four content-dependent results and hide size-equivalent choices.
- Resize oversized images directly from the result card or inspector with customizable presets, custom dimensions, and automatic recompression.
- Add an optional **Compress with Lithe** item to the Finder top-level context menu (prompted on first open, toggleable in **Settings → General**, and refreshed automatically after updates).
- Built-in automatic updates powered by Sparkle with EdDSA verification and incremental delta patches.
- Native macOS localization in Simplified Chinese, Traditional Chinese, and English (including the Finder extension).
- Drop additional images directly into the result panel to compress, drag out results, reveal them in Finder, create ZIP files, or move originals to Trash with session undo.
- Keep originals safe with immutable snapshots and non-destructive output.

## Install

1. Open the downloaded DMG.
2. Drag Lithe into Applications.
3. If macOS shows a warning on first launch, right-click Lithe and choose **Open**.

## CLI & AI Integration

Lithe bundles a headless CLI and `stdio` MCP server at `/Applications/Lithe.app/Contents/Helpers/lithe` (isolated from the GUI app). Copy the setup prompt from **Settings → General**, or follow the guides directly:

- [AI setup guide](docs/ai-setup.md) (CLI symlink, Agent Skill installation, and MCP configuration)
- [Agent Skill](skills/lithe/SKILL.md)

## Build

```bash
./run-tests.sh
./build.sh
./package-dmg.sh
```

Build output is stored in `.build/`. The current version is defined in [`VERSION`](VERSION). See [TODO.md](TODO.md) for planned improvements.

## License

Lithe is open source under [GPL-3.0-or-later](LICENSE). Bundled dependency notices are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Another Project

[Copied](https://github.com/OM-KEN/Copied) is a complete, standalone macOS clipboard assistant that adds visual feedback and useful actions after you copy.
