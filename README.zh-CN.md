# Lithe

[English](README.md)

Lithe 是一款轻量的 macOS 图片压缩工具。它会自动压缩静态 JPG、PNG、WebP、HEIC、AVIF、TIFF 与 BMP 图片，需要时也可以打开检查窗口仔细比较结果。

[下载 Lithe 1.6.0](https://github.com/OM-KEN/Lithe/releases/download/v1.6.0/Lithe-1.6.0.dmg) · 需要 macOS 14 或更高版本

## 功能

- 压缩静态 JPG、PNG、WebP、HEIC/HEIF、AVIF、TIFF 和 BMP 图片（自动识别并保护动图、多页 TIFF 及 16-bit/CMYK TIFF）。
- 默认保留 HDR JPEG 与 HDR HEIC 的 HDR 增益图效果，支持在设置或检查窗口中随时去除 HDR 以获得更小体积，并在检查窗口实时对比 HDR 高光。
- 可在 **设置 → 通用** 配置自动格式转换（允许不透明 PNG 自动转 JPG、可选传统格式自动转 WebP），检查窗口内也支持任意格式按需切换为 WebP。
- 在检查窗口中同步缩放和平移图片。
- JPEG、WebP、HEIC 与 AVIF 均支持三档快捷质量或 10 级高级调节。
- PNG 会按图片内容准备最多四个有明显体积差异的真实结果，避免重复档位。
- 在结果卡片或检查窗口中一键缩放超大图片并自动重压缩，支持自定义尺寸提醒阈值、可排序快捷预设与自定义尺寸。
- 可选在访达一级右键菜单中添加「用 Lithe 压缩」（首次打开时提醒，随时可在 **设置 → 通用** 中开关，并在更新后自动同步）。
- 内置基于 Sparkle 的应用内自动更新，支持 EdDSA 签名校验与增量补丁。
- 原生支持简体中文、繁體中文与英文界面（含访达右键扩展），自动跟随 macOS 系统语言。
- 支持直接拖入更多图片到结果面板继续压缩，也可拖出结果、在 Finder 中显示、创建 ZIP，或将原图移到废纸篓并在当前会话撤销。
- 通过不可变快照保护原图，始终以非破坏方式生成结果。

## 安装

1. 打开下载的 DMG。
2. 将 Lithe 拖入“应用程序”。
3. 如果首次启动出现 macOS 提示，请右键 Lithe，选择“打开”。

## 命令行与 AI 集成

Lithe 在 `/Applications/Lithe.app/Contents/Helpers/lithe` 内置了与界面完全隔离的命令行工具与 `stdio` MCP 服务。可在 **设置 → 通用** 底部复制配置提示词，或直接查看：

- [AI 接入指南](docs/ai-setup.md)（CLI 软链接、Agent Skill 安装与 MCP 配置）
- [Agent Skill](skills/lithe/SKILL.md)

## 构建

```bash
./run-tests.sh
./build.sh
./package-dmg.sh
```

构建产物位于 `.build/`。当前版本记录在 [`VERSION`](VERSION) 中，后续计划见 [TODO.md](TODO.md)。

## 许可

Lithe 以 [GPL-3.0-or-later](LICENSE) 开源，内嵌依赖的许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 另一个项目

[Copied](https://github.com/OM-KEN/Copied) 是一款完整、独立的 macOS 剪贴板助手，在复制后提供直观反馈和快捷操作。
