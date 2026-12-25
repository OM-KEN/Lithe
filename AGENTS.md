# Lithe

原生 Swift / SwiftUI / AppKit 图片压缩工具，支持 macOS 14 及以上。源码在仓库根目录，`.build/` 是生成物。遵循相邻代码风格，四空格缩进，界面使用语义颜色和 SF Symbols。

## 先保护用户文件

- 原图快照不可变。绝不覆盖原件或未经核实的用户修改。清理废弃会话前核对 Lithe 创建的标记，不按目录名猜测归属。
- 压缩逻辑放在 `CompressionEngine.swift`，与窗口、Finder 和剪贴板解耦（无非标准 ICC 的 sRGB/RGB JPEG 通过无压缩二进制 `PPM` 规范化输入给 `cjpegli` 提速，Display P3 等广色域保持 PNG 规范化输入以保留 ICC；`StructuralSimilarity` 采用单遍 `SIMD4<Int32>` 整数累加）。外部工具统一由 `ToolRunner.swift` 通过可执行文件 URL 和参数数组调用。
- `SessionCoordinator.swift` 和 `SessionModel.swift` 管理会话，`FileLifecycle.swift` 管理快照、候选结果和原子替换。保留取消和代次校验，旧任务不能发布结果或覆盖当前进度（GUI 多图批量采用每项独立 `CompressionEngine` / `ToolRunner` 的受控并发，支持按项精准取消、索引归位剪贴板顺序及固定输出目录发布加锁防撞名；`SessionItem` 缓存 `publishedOutputExists` / `sourceFileExists` 并在显式刷新点或文件操作前更新）。
- 启动入口见 `LitheApp.swift`，设置窗口与页签见 `SettingsView.swift`，结果与对比界面见 `ResultUI.swift`、`InspectorUI.swift`（检查视图画布通过 `wantsUpdateLayer` 直接以 `CALayer.contents = cgImage` 渲染，避免 CPU `ContentLayer` 局部重绘并在窗口附着时做物理像素对齐，大图由 `InspectorImageCache` 后台异步解码并受限 `NSCache` 缓存、先以文件头/已知尺寸同步定框，列间分隔由实底 `SwissOptics.hairline`（`lightHairline`/`darkHairline`）绘制避免透明窗口漏缝，macOS 26 工具栏「建议检查」复用系统单层玻璃胶囊、切离或关闭检查页即清除 `reviewRecommended` 并在退出时清空选区；结果面板顶栏左侧为可点击无底色 `LitheLogoMarkView` 直达关于页、主百分比居中且悬浮切换为节省体积，底部提示胶囊带原生 `.borderless` 关闭按钮，特殊状态卡片悬浮淡出遮罩露出原图并以 `.compositingGroup()` + `.strokeBorder` 消除圆角抗锯齿白边，拖拽由 `ImageDragPreview` 生成保持原比例圆角阴影预览并在多选时启用 `.pile` 堆叠，选中 1 张或多张后底部统一为选区作用域 4 按钮：调整尺寸、打包、移除、删除原图，支持 `BatchResizePolicy` / `BatchResizePopoverView` 批量缩放与批量移除，超过 3 张时通过 `ResultPanelExpansionState` 在压缩中或压缩后鼠标移入自动展开而非滚动展开，全屏压缩动画遮罩期跳过底层扫光动画；共享色板、由 `SwissPointerTracker` 隔离指针观察作用域并静态缓存色标的单层平滑鼠标高光 `SwissCursorGlint`、宽幅高斯扫光 `SwissHorizontalScanSweep`、访达风格纯色选中块 `SwissSelectionTile`（块内叠加裁切鼠标光效）、原生胶囊修饰 `swissNativeGlassCapsule()`、刻度标尺与贴底按钮组件 `SwissDockActionButtonStyle` 在 `SwissOpticsTheme.swift`，不编入无头 CLI 助手；`CompressionAnimation.metal` / `CompressionAnimationView.swift` 支持深/浅双色外观，浅色发光点采用参考深色的多层主题色辐射场与柔光光束，由 `ResultPanelController` 在显示前同步更新并以同色渐变兜底避免首帧闪现，化雾原点与文字按顶部像素锚定避免展开位移，揭晓文字淡出由 SwiftUI 原生动画驱动）。检查更新与问题反馈在 `AppUpdateModels.swift`、`AppUpdateService.swift`、`ImportantUpdateWindowController.swift`、`FeedbackSupport.swift`（按本地自然日每日首次启动静默检查 GitHub Latest Release，失败保留 1 小时重试冷却，支持 `<!-- lithe:important-update -->` 重要更新弹窗、结果面板顶栏绿色更新入口直达关于页及邮件/GitHub 反馈；不编入无头 CLI 助手）。应用图标源在 `AppIcon.icon/`（由 `build.sh` 调用 `xcrun actool` 编译至 `Contents/Resources/Assets.car`，含浅色与深海 `#182438 → #10141F` 深色外观渐变，避免 macOS 26+ 在 `16/32pt` 下套灰框，同时将透明图形 `AppIcon.icon/Assets/motif.png` 拷贝至 `Contents/Resources/LitheLogoMark.png` 供顶栏使用），同时保留 `AppIcon.icns`（`16–1024px`）兜底 macOS 14/15。访达右键扩展在 `FinderSyncExtension/`，由 `FinderExtensionManager.swift` 通过 `/usr/bin/pluginkit` 管理开关并编译至 `Contents/PlugIns/LitheFinderSync.appex`（应用启动时通过 `FinderExtensionState.shared` 预热并跨设置页签持久化状态，避免切回通用页重播开关动画；仅扩展开启最小 `app-sandbox`，通过 `DistributedNotificationCenter` + `openApplication` 传递路径字符串；勿在扩展内对父级 `.app` 调 `Bundle(url:)` 或直接用 `NSWorkspace.shared.open` 传文件 URL；右键菜单模板图标 `FinderSyncExtension/LitheMenuIcon.pdf` 拷贝至扩展 `Contents/Resources/` 并在 `FinderSync.swift` 按 `AppleInterfaceStyle` 着色为 `16/32px` 位图且保留 `isTemplate = true`，避免深色模式下 PDF 模板标记经 XPC 丢失）。无头 CLI 与 `stdio` MCP 在 `HeadlessCompression.swift`、`LitheCLI.swift`、`LitheMCPServer.swift`，独立编译至 `Contents/Helpers/lithe`（不链接 UI / `FinderSync` 框架、使用独立临时目录和 `flock` 锁，与 GUI 严格隔离）；AI 接入指南与 Skill 单源维护在 `docs/ai-setup.md`、`skills/lithe/SKILL.md` 并内置到 `Contents/Resources/AI/`。新增源码、着色器或资源时核对 `build.sh` 的编译与拷贝步骤。

## 按影响验证

- 纯文档只核对内容、命令和链接。局部视觉修改用实际构建查看受影响的面板或检查器，保留截图。涉及进度和动效时对照快速完成、正常完成和取消等相关场景。
- 压缩、输出文件、会话、并发、剪贴板、CLI / MCP 或工具链改动运行 `./run-tests.sh`。该脚本统一执行核心测试、CLI / MCP 端到端冒烟与四个编解码工具的架构、依赖和样例检查，不支持按测试名筛选。
- 回归用例写在 `Tests/CoreTests.swift`，用描述性的 lowerCamelCase 命名，在 `CoreTests.main` 中调用，覆盖真实生产路径。
- 验证应用集成、资源、签名或依赖时运行 `./build.sh`。它生成并校验 arm64 / x86_64 通用应用 `.build/Lithe.app`、通用辅助二进制 `Contents/Helpers/lithe` 及通用访达扩展 `Contents/PlugIns/LitheFinderSync.appex`（`lipo -verify_arch` 需逐架构调用）。若正从该路径运行，先确认无在途压缩，保留用户结果后再退出。
- 发布前跑完整测试和发布打包。不要只凭测试程序通过就认定应用已打包，或凭构建成功认定用户当前运行的是新版。

## Git 与发布

- 默认直接在 main 工作。未经明确要求，不新建工作树、分支或 PR，不执行 pull 或 rebase。提交使用简短祈使句，一次只处理一个主题。提交、推送和发布分别需要授权。
- 版本来自 `VERSION`。默认构建为临时签名。本地 DMG 用 `./package-dmg.sh`，发布包用 `./package-dmg.sh --release`，后者要求通过 `LITHE_SIGN_IDENTITY` 指定 Apple Development 身份。
- `Vendor/` 保存通用二进制和许可。仅在明确更新对应编解码工具时使用 `vendor-*.sh`，普通构建不重新编译供应商工具。
