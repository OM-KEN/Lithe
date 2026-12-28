# Lithe AI 与命令行接入指南

本指南同时内置于 `Lithe.app/Contents/Resources/AI/ai-setup.md`（离线可用、与当前版本严格一致）并托管于仓库 `docs/ai-setup.md`（补充最新客户端路径说明）。

Lithe 提供独立无头可执行文件（CLI + MCP `stdio`）：

- **可执行文件路径**：`<appPath>/Contents/Helpers/lithe`（默认 `/Applications/Lithe.app/Contents/Helpers/lithe`）
- **重要**：切勿调用 `Contents/MacOS/Lithe` 或 `Contents/MacOS/lithe` 作为命令行/MCP 入口。`Helpers/lithe` 与 GUI 进程完全隔离，不启动窗口、不读写 GUI 偏好、不触发剪贴板/废纸篓副作用，也不常驻后台或监听网络端口。

---

## 1. 自检

先确认可执行文件、版本和 5 个内嵌编解码器（`oxipng`、`pngquant`、`cjpegli`、`jpegtran`、`cwebp`）均就绪。如果 `Lithe.app` 不在 `/Applications`，请先检查 `~/Applications/Lithe.app` 或用 `mdfind "kMDItemCFBundleIdentifier == 'com.lithe.app'"` 定位实际 `.app` 路径并替换 `<appPath>`：

```bash
"<appPath>/Contents/Helpers/lithe" version --json
```

若命令返回退出码 `0` 且 `allToolsAvailable: true`，再继续配置对应客户端；若本机确实未安装 Lithe，请明确告知用户并提供下载页 `https://github.com/OM-KEN/Lithe/releases`，按用户意愿决定先安装或临时改用其他本地工具。

---

## 2. 配置方式（按客户端二选一或同时配置）

### 分支 A：Coding Agent（支持终端执行）

适用于 Claude Code、Codex、Cursor、Antigravity 等可执行本地命令的助手。

1. **免密建立 `lithe` 软链接**

   ```bash
   mkdir -p ~/.local/bin
   ln -sf "<appPath>/Contents/Helpers/lithe" ~/.local/bin/lithe
   ```

   如果 `~/.local/bin` 不在 `$PATH` 中，提示用户将其加入 Shell 配置，或在获得授权后改为链接到 `/usr/local/bin/lithe`。

2. **安装 Agent Skill**

   将内置 `"<appPath>/Contents/Resources/AI/SKILL.md"`（或仓库中的 `skills/lithe/SKILL.md`）复制到对应客户端的全局 Skills 目录下的 `lithe/SKILL.md`：

   | 客户端 | macOS 常见全局 Skill 路径 |
   | :--- | :--- |
   | Claude Code | `~/.claude/skills/lithe/SKILL.md` |
   | Cursor | `~/.cursor/skills/lithe/SKILL.md` |
   | Codex | `~/.codex/skills/lithe/SKILL.md` |
   | Antigravity | `~/.gemini/config/skills/lithe/SKILL.md`（跨工具标准：`~/.agents/skills/lithe/SKILL.md`） |
   | 其他兼容客户端 | 对应全局 Skills 目录下的 `lithe/SKILL.md` |

   示例：

   ```bash
   mkdir -p "<skillDir>/lithe"
   cp "<appPath>/Contents/Resources/AI/SKILL.md" "<skillDir>/lithe/SKILL.md"
   ```

   客户端目录约定可能随版本调整；若未命中，请结合当前客户端文档或在线版 `docs/ai-setup.md` 核对。

3. **冒烟验证**

   ```bash
   lithe version --json
   ```

### 分支 B：MCP 客户端（如 Claude Desktop）

1. 在客户端 MCP 配置的 `mcpServers` 中**合并**以下条目（不要覆盖已有其他服务；安装目录不同时替换 `/Applications/Lithe.app`）：

   ```json
   {
     "mcpServers": {
       "lithe": {
         "command": "/Applications/Lithe.app/Contents/Helpers/lithe",
         "args": ["mcp"]
       }
     }
   }
   ```

   Claude Desktop（macOS）默认配置文件：`~/Library/Application Support/Claude/claude_desktop_config.json`。

2. 完全退出并重启客户端（macOS 按 `Cmd + Q`），确认工具列表出现 `compress_images` 与 `inspect_images`。

> `lithe mcp` 通过 `stdio` 使用 newline-delimited JSON-RPC 2.0 通信，`stdout` 严格只输出 JSON 协议消息，诊断信息走 `stderr`；收到 EOF / `SIGINT` / `SIGTERM` 会自动取消在途任务并清理独立临时目录。

---

## 3. 使用守则与职责分工

1. **直接批量压缩，避免冗余探测**
   - 普通压图直接批量调用 `lithe compress <paths...> --json`（或 MCP `compress_images`），不要先逐张调用 `inspect` / `inspect_images`。
   - 仅当用户只想知道格式、尺寸、体积、透明通道等信息而不压缩时，才调用 `inspect` / `inspect_images`。

2. **智能格式转换与 HDR 分工**
   - **AI 判断是否允许转换格式**：先结合用户意图与项目文件引用（代码、HTML、CSS、Markdown、资源清单等）。若必须固定后缀，显式传目标 `--format`（或 `--no-png-to-jpeg` / MCP `allowPngToJpeg: false`）。上下文不确定时，优先使用默认非破坏输出（不传 `--in-place`）。
   - **Lithe 判断是否值得转换格式**：默认 `--format auto` 允许不透明 PNG 在体积明显更小且画质达标时自动转为 JPEG（带透明通道保持 PNG）；开启 `--auto-webp`（MCP：`allowAutoWebp: true`）后，传统格式（JPG / PNG / TIFF / BMP）在 WebP 体积与画质更优时自动转为 WebP，HEIC / AVIF 自动保持原格式。
   - **BMP 与 HDR**：无压缩 BMP 在 `--format auto` 且未开启 `--auto-webp`/缩放时返回 `status: "needs_format_conversion"`，可按需使用 `--format webp|png|jpeg` 或 `--auto-webp` 转换。HDR JPEG / HEIC 默认保留 HDR 增益图，传 `--strip-hdr`（MCP：`preserveHdr: false`）可移除增益图输出更小的 SDR；转换为不支持 HDR 的格式时会自动转为 SDR。
   - **发生转换时必须提醒**：返回 `formatChanged: true` 时，主动向用户说明原/新格式与路径；仅在授权范围内同步更新项目引用。

3. **文件安全与原地替换**
   - 默认非破坏输出为同目录 `<stem>-Lithed.<ext>`（重名自动递增编号），保留原图。
   - `-o` / `--output` 仅用于单图，且指向原图路径时会直接报错拒绝（绝不隐式原地替换）。
   - `--in-place` 仅在用户明确要求原地替换时使用：替换前会复核原图与不可变快照的内容指纹；若压缩期间原图被外部修改，Lithe 会中止替换/删除并保留用户文件。不透明 PNG 自动转 JPEG 时会写入同名 `.jpg`（绝不把 JPEG 字节写进 `.png`）；若同目录已存在独立 `.jpg` 且未传 `--overwrite`，则报错并保留两个原件。

4. **无需压缩、需转格式与人工复核**
   - `status: "no_benefit"`：原图已是较优结果，保持原图不变并如实告知，不要强行重压。
   - `status: "needs_format_conversion"`：如无压缩 BMP 需要指定目标格式（`--format webp|png|jpeg`）或 `--auto-webp` 才能压缩。
   - `reviewRecommended: true`：将原图路径与输出文件路径一并列给用户人工核对。**严禁执行或建议 `open -a Lithe <文件>`**——这会触发新的 GUI 压缩任务，并可能按用户的 GUI 设置自动复制结果到剪贴板或将原图移至废纸篓。

---

## 4. 命令与 MCP 速查

### CLI 子命令

| 子命令 | 说明 |
| :--- | :--- |
| `lithe compress <paths...> [options]` | 单张或批量压缩、转换或缩放静态 JPG / PNG / WebP / HEIC / AVIF / TIFF / BMP |
| `lithe inspect <paths...> [--json]` | 查看格式、宽高、体积、透明通道、动态 PNG、ICC 与 HDR 增益图信息 |
| `lithe mcp` | 启动标准 `stdio` MCP Server |
| `lithe version [--json]` | 输出版本、内嵌工具路径与内置 AI 文档路径自检 |
| `lithe --help` / `lithe <cmd> --help` | 输出简明用法 |

### `lithe compress` 常用参数

| 参数 | 取值 / 说明 | 默认值 |
| :--- | :--- | :--- |
| `--preset` | `smaller \| balanced \| clearer`（与 `--quality` 互斥） | `balanced` |
| `--quality` | `1` – `10`（与 `--preset` 互斥） | 无 |
| `--format` | `auto \| jpeg \| jpg \| png \| webp \| heic \| avif \| tiff \| bmp` | `auto` |
| `--no-png-to-jpeg` | 禁止自动将不透明 PNG 转为 JPEG | 允许 |
| `--auto-webp` | 允许传统格式（JPG / PNG / TIFF / BMP）择优自动转为 WebP | 关闭 |
| `--strip-hdr` | 移除 HDR 增益图输出 SDR（默认保留 HDR） | 关闭（保留 HDR） |
| `--png-colors` | `64 \| 128 \| 192 \| 256`（仅用于 PNG 输出） | 无 |
| `--scale` | `1` – `99`（百分比缩小，与下面尺寸参数互斥） | 无 |
| `--max-width` / `--max-height` / `--max-long-edge` | 正整数像素（等比缩小，不放大，三者互斥） | 无 |
| `-o, --output <path>` / `--out-dir <dir>` / `--in-place` | 输出模式（三者互斥） | 非破坏 `-Lithed` |
| `--overwrite` | 允许覆盖已存在的目标文件 | 关闭 |
| `--dry-run` | 仅评估并输出结果，不写入磁盘 | 关闭 |
| `--recursive` | 传入目录时递归扫描受支持的静态图片 | 关闭 |
| `--jobs <n>` | 批量并发数（每任务独立引擎实例） | `min(2, max(1, CPU核数 / 2))` |
| `--json` | 向 `stdout` 输出单份 `schemaVersion: 1` 结构化 JSON | 关闭 |

常用示例：

```bash
# 批量压缩并将传统格式择优转为 WebP
lithe compress ./assets --recursive --auto-webp --json

# 将 BMP / HEIC / TIFF 显式转换为 WebP
lithe compress photo.heic scan.tiff raw.bmp --format webp --json

# 移除 HDR JPEG/HEIC 的 HDR 增益图以进一步减小体积
lithe compress hdr-photo.heic --strip-hdr --json
```

- **退出码**：`0` 全部成功（含 `no_benefit` 与 `needs_format_conversion`），`1` 存在单张或部分失败（或 `version` 检测到工具缺失），`2` 参数非法或入口路径错误。
- **关键 JSON 字段**：`summary`（含 `total`、`compressed`、`noBenefit`、`needsFormatConversion`、`failed` 与字节节省）与 `results[]`（`status`、`inputPath`、`outputPath`、`inputFormat`、`outputFormat`、`formatChanged`、`replacedOriginal`、`hasTransparency`、`sourceHasHDRGainMap`、`preservesHDRGainMap`、`originalSize`、`outputSize`、`inputBytes`、`outputBytes`、`savedBytes`、`savedPercent`、`ssim`、`backend`、`reviewRecommended`、`notice`、`error`）；`inspect` 每项额外包含 `hasHDRGainMap`。

### MCP 工具

- `compress_images`：`paths`、`preset`、`quality`、`format`（`auto` / `jpeg` / `png` / `webp` / `heic` / `avif` / `tiff` / `bmp`）、`allowPngToJpeg`（默认 `true`）、`allowAutoWebp`（默认 `false`）、`preserveHdr`（默认 `true`）、`pngColors`、`resize`（`scale` / `maxWidth` / `maxHeight` / `maxLongEdge`）、`outputPath`、`outputDir`、`inPlace`、`overwrite`、`dryRun`、`recursive`、`jobs`。
- `inspect_images`：`paths`。
- 返回同时包含可读摘要 `content` 和与 CLI `--json` 同构的 `structuredContent`；业务/参数错误返回 `isError: true`。

### 常见排查

若移动、重装或自定义安装了 `Lithe.app` 导致 `lithe` 断链或报错找不到工具，先运行：

```bash
mdfind "kMDItemCFBundleIdentifier == 'com.lithe.app'"
```

定位新的 `<appPath>`，重新指向 `<appPath>/Contents/Helpers/lithe` 建立软链接（或更新 MCP `command`），再执行 `lithe version --json` 确认退出码为 `0` 且 `allToolsAvailable: true`。如确认本机未安装 Lithe，可从 `https://github.com/OM-KEN/Lithe/releases` 下载安装。
