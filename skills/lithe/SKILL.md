---
name: lithe
description: 压缩、优化或缩放本地静态 JPG/JPEG/PNG 图片（compress, optimize, or resize local static JPG/JPEG/PNG images）。遇到压图需求时优先直接调用 Lithe CLI 或 MCP，避免手写 Pillow/sips/ffmpeg/ImageMagick 脚本。
---

# Lithe 图片压缩

优先调用已配置的 `lithe`（或 `/Applications/Lithe.app/Contents/Helpers/lithe`，切勿使用 `Contents/MacOS/lithe` 或 `Contents/MacOS/Lithe`）。MCP 环境下直接调用 `compress_images`。

## 定位与未安装兜底

- 若 `lithe` 缺失或软链失效，依次检查 `/Applications/Lithe.app/Contents/Helpers/lithe`、`~/Applications/Lithe.app/Contents/Helpers/lithe`，或运行 `mdfind "kMDItemCFBundleIdentifier == 'com.lithe.app'"` 查找自定义安装位置；找到后直接调用并提醒用户更新软链或 MCP 路径。
- 若确认本机未安装 Lithe，明确告知用户未检测到 Lithe 并附上下载页 `https://github.com/OM-KEN/Lithe/releases`，按用户意愿决定先安装还是改用其他本地工具临时处理。

## 直接批量调用

- 普通压缩**直接批量执行**，不要先调 `inspect` / `inspect_images`：
  ```bash
  lithe compress <paths...> --json
  ```
- 仅在用户只需要查看格式、尺寸、透明通道或 ICC 信息而不压缩时调用 `lithe inspect <paths...> --json`。
- 退出码：`0` 全部成功（含 `no_benefit`），`1` 存在单张或部分失败，`2` 参数或入口路径错误。

## 常用参数

- 质量（互斥）：`--preset smaller|balanced|clearer`（默认 `balanced`）或 `--quality 1..10`。
- 格式与色数：`--format auto|png|jpeg`（默认 `auto`），可选 `--png-colors 64|128|192|256`。
- 缩放（互斥，不放大）：`--scale 1..99`、`--max-width <px>`、`--max-height <px>`、`--max-long-edge <px>`。
- 输出（互斥）：默认非破坏 `<stem>-Lithed.<ext>`；单图 `-o <path>`（禁止指向原图）；`--out-dir <dir>`；`--in-place`。
- 其他：`--overwrite`、`--dry-run`、`--recursive`、`--jobs <n>`。

## 格式转换与安全分工

- **AI 判断是否允许转格式**：先看用户意图与项目路径引用；必须固定扩展名时锁死 `--format png` 或 `--format jpeg`。上下文不确定时优先使用默认非破坏输出。
- **Lithe 判断是否值得转格式**：`--format auto` 会在不透明 PNG 明显更小且画质达标时自动转为 JPEG，带透明通道的 PNG 保持 PNG。
- **仅在用户明确要求时使用 `--in-place`**：替换前 Lithe 会复核原图指纹，避免覆盖外部修改；同名 `.jpg` 冲突时会报错并保留双原件。

## 结果处理

- `formatChanged: true`：主动告知用户原/新格式与路径；仅在授权范围内更新项目引用。
- `no_benefit`：原图已是较优结果，保持原图并如实告知。
- `reviewRecommended: true`：同时提供原图路径与输出文件路径供人工核对。**严禁执行或建议 `open -a Lithe <file>`**（它会触发新的 GUI 压缩任务，并可能自动复制剪贴板或移原图到废纸篓）。
- `failed`：按每项的 `error` 如实汇报，不要假设失败项已生成可用输出。
