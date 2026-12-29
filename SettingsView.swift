import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum LitheSettingsTab: String, CaseIterable, Identifiable {
    case general
    case resize
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: L10n.tr("settings.tab.general", fallback: "通用")
        case .resize: L10n.tr("settings.tab.resize", fallback: "调整尺寸")
        case .about: L10n.tr("settings.tab.about", fallback: "关于")
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .resize: "arrow.down.right.and.arrow.up.left"
        case .about: "info.circle"
        }
    }

    var toolbarItemIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("com.lithe.settings.\(rawValue)")
    }
}

@Observable
@MainActor
final class LitheSettingsNavigation {
    var selectedTab: LitheSettingsTab = .general
}

struct LitheSettingsView: View {
    var body: some View {
        TabView {
            LitheGeneralSettingsTab()
                .tabItem {
                    Label(LitheSettingsTab.general.title, systemImage: LitheSettingsTab.general.symbolName)
                }
                .tag(LitheSettingsTab.general)

            LitheResizeSettingsTab()
                .tabItem {
                    Label(LitheSettingsTab.resize.title, systemImage: LitheSettingsTab.resize.symbolName)
                }
                .tag(LitheSettingsTab.resize)

            LitheAboutSettingsTab()
                .tabItem {
                    Label(LitheSettingsTab.about.title, systemImage: LitheSettingsTab.about.symbolName)
                }
                .tag(LitheSettingsTab.about)
        }
        .frame(width: 460)
    }
}

struct LitheSettingsWindowContentView: View {
    let navigation: LitheSettingsNavigation
    let onLayoutChange: () -> Void

    var body: some View {
        Group {
            switch navigation.selectedTab {
            case .general:
                LitheGeneralSettingsTab(onLayoutChange: onLayoutChange)
            case .resize:
                LitheResizeSettingsTab(onLayoutChange: onLayoutChange)
            case .about:
                LitheAboutSettingsTab(onLayoutChange: onLayoutChange)
            }
        }
        .frame(width: 460)
    }
}

enum LitheAIOnboardingPrompt {
    static let onlineSetupGuideURL = "https://raw.githubusercontent.com/OM-KEN/Lithe/main/docs/ai-setup.md"

    static func prompt(appBundlePath: String = Bundle.main.bundlePath) -> String {
        var normalizedPath = appBundlePath
        while normalizedPath.count > 1, normalizedPath.hasSuffix("/") {
            normalizedPath.removeLast()
        }
        let setupGuidePath = "\(normalizedPath)/Contents/Resources/AI/ai-setup.md"
        let cliPath = "\(normalizedPath)/Contents/Helpers/lithe"
        let skillPath = "\(normalizedPath)/Contents/Resources/AI/SKILL.md"
        return L10n.fmt(
            "settings.ai.prompt",
            fallback: "请先阅读本机内置的 Lithe AI 接入指南 \"%@\"（如需查看最新客户端路径说明可补充参考 %@），并结合你当前运行的环境，帮我配置本机的 Lithe（可执行文件：\"%@\"，Skill 文件：\"%@\"），让你以后压缩或缩放本地 JPG / PNG / WebP / HEIC / AVIF / TIFF / BMP 图片时直接调用它。",
            setupGuidePath,
            onlineSetupGuideURL,
            cliPath,
            skillPath
        )
    }
}

struct LitheGeneralSettingsTab: View {
    var onLayoutChange: () -> Void = {}
    var finderExtensionState: FinderExtensionState = .shared

    @AppStorage(LitheDefaults.autoCopyResults) private var autoCopyResults = true
    @AppStorage(LitheDefaults.autoTrashOriginals) private var autoTrashOriginals = false
    @AppStorage(LitheDefaults.autoTrashConfirmationSeen) private var confirmationSeen = false
    @AppStorage(LitheDefaults.autoCloseInterval) private var autoCloseInterval = 10.0
    @AppStorage(LitheDefaults.fixedOutputDirectory) private var fixedOutputDirectory = ""
    @AppStorage(LitheDefaults.allowAutoConvertOpaquePNGToJPEG) private var allowAutoPNGToJPEG = true
    @AppStorage(LitheDefaults.allowAutoConvertToWebP) private var allowAutoConvertToWebP = false
    @AppStorage(LitheDefaults.preserveHDRGainMap) private var preserveHDRGainMap = true
    @State private var showingTrashConfirmation = false
    @State private var didCopyAIPrompt = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        Form {
            Section(L10n.tr("settings.general.afterCompletion", fallback: "完成后")) {
                Toggle(L10n.tr("settings.general.autoCopy", fallback: "把压缩结果复制到剪贴板"), isOn: $autoCopyResults)
                Toggle(L10n.tr("settings.general.autoTrash", fallback: "把原图移到废纸篓"), isOn: Binding(
                    get: { autoTrashOriginals },
                    set: { value in
                        if value, !confirmationSeen {
                            showingTrashConfirmation = true
                        } else {
                            autoTrashOriginals = value
                        }
                    }
                ))
                Picker(L10n.tr("settings.general.autoClose", fallback: "结果窗口自动关闭"), selection: $autoCloseInterval) {
                    Text(L10n.tr("settings.general.autoClose.10s", fallback: "10 秒")).tag(10.0)
                    Text(L10n.tr("settings.general.autoClose.30s", fallback: "30 秒")).tag(30.0)
                    Text(L10n.tr("settings.general.autoClose.never", fallback: "永不")).tag(0.0)
                }
            }

            Section(L10n.tr("settings.general.outputLocation", fallback: "输出位置")) {
                LabeledContent(L10n.tr("settings.general.saveLocation", fallback: "保存位置")) {
                    Menu {
                        Button {
                            fixedOutputDirectory = ""
                        } label: {
                            HStack {
                                Text(L10n.tr("settings.general.sameAsOriginal", fallback: "与原图相同"))
                                if fixedOutputDirectory.isEmpty {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        if !fixedOutputDirectory.isEmpty {
                            Button {
                                // Keep current directory selected.
                            } label: {
                                HStack {
                                    Text(outputDirectoryDisplayName)
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        Divider()
                        Button(L10n.tr("settings.general.chooseFolder", fallback: "选择文件夹…")) { chooseOutputDirectory() }
                    } label: {
                        Label(
                            fixedOutputDirectory.isEmpty ? L10n.tr("settings.general.sameAsOriginal", fallback: "与原图相同") : outputDirectoryDisplayName,
                            systemImage: fixedOutputDirectory.isEmpty ? "doc.on.doc" : "folder"
                        )
                    }
                    .fixedSize()
                }
                if !fixedOutputDirectory.isEmpty {
                    HStack(spacing: 8) {
                        Text(abbreviatedOutputDirectory)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(fixedOutputDirectory)
                        Spacer()
                        Button(L10n.tr("common.showInFinder", fallback: "在 Finder 中显示")) {
                            NSWorkspace.shared.activateFileViewerSelecting([
                                URL(fileURLWithPath: fixedOutputDirectory, isDirectory: true)
                            ])
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                    }
                }
            }

            Section(L10n.tr("settings.general.formatAndHDR", fallback: "格式与 HDR")) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        L10n.tr("settings.general.autoPNGToJPEG", fallback: "允许自动将不透明 PNG 转为 JPG"),
                        isOn: $allowAutoPNGToJPEG
                    )
                    Text(L10n.tr(
                        "settings.general.autoFormat.description",
                        fallback: "允许自动转换格式，以获得更小体积和更好视觉效果。"
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        L10n.tr("settings.general.autoConvertToWebP", fallback: "允许自动转为 WebP"),
                        isOn: $allowAutoConvertToWebP
                    )
                    Text(L10n.tr(
                        "settings.general.autoConvertToWebP.description",
                        fallback: "JPEG / PNG / TIFF / BMP 在 WebP 体积与视觉效果更优时自动转为 WebP；HEIC / AVIF 自动保持原格式。所有格式仍可在检查页手动切换为 WebP。"
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        L10n.tr("settings.general.preserveHDR", fallback: "保留 HDR 效果"),
                        isOn: $preserveHDRGainMap
                    )
                    Text(L10n.tr(
                        "settings.general.preserveHDR.description",
                        fallback: "关闭后会移除 HDR 增益图以获得更小体积，也可在检查页对单张图片单独开关。"
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section(L10n.tr("settings.general.finder", fallback: "访达")) {
                Toggle(
                    L10n.tr("settings.general.finder.toggle", fallback: "在右键菜单显示「用 Lithe 压缩」"),
                    isOn: Binding(
                        get: { finderExtensionState.status.isEnabled },
                        set: { finderExtensionState.setEnabled($0) }
                    )
                )
                .id(finderExtensionState.hasLoadedInitialStatus)
                .disabled(finderExtensionState.isUpdating || finderExtensionState.status == .unavailable)

                if let finderExtensionNotice {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(finderExtensionNotice)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if finderExtensionState.needsManualSetup || isFinderExtensionError {
                            Button(L10n.tr("settings.general.finder.openSettings", fallback: "打开系统设置…")) {
                                FinderExtensionManager.shared.openSystemSettings()
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 12))
                        }
                    }
                }
            }

            Section(L10n.tr("settings.general.aiCLI", fallback: "AI 与命令行")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Text(L10n.tr("settings.general.aiCLI.setup", fallback: "接入配置"))
                        Spacer()
                        Button {
                            copyAIPrompt()
                        } label: {
                            Label(
                                didCopyAIPrompt
                                    ? L10n.tr("settings.general.aiCLI.copied", fallback: "已复制")
                                    : L10n.tr("settings.general.aiCLI.copyPrompt", fallback: "复制配置提示词"),
                                systemImage: didCopyAIPrompt ? "checkmark" : "doc.on.doc"
                            )
                            .labelStyle(.titleAndIcon)
                        }
                        .fixedSize()
                        .help(L10n.tr("settings.general.aiCLI.copyPrompt.help", fallback: "复制包含当前 Lithe 路径的 AI 配置提示词"))
                    }

                    Text(L10n.tr("settings.general.aiCLI.description", fallback: "将提示词发送给 AI 助手，让它直接使用 Lithe。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: fixedOutputDirectory) { _, _ in
            onLayoutChange()
        }
        .onChange(of: finderExtensionNotice) { _, _ in
            onLayoutChange()
        }
        .onChange(of: finderExtensionState.needsManualSetup) { _, _ in
            onLayoutChange()
        }
        .onAppear {
            finderExtensionState.refreshIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            finderExtensionState.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .litheFinderExtensionStatusDidChange)) { notification in
            finderExtensionState.handleStatusDidChangeNotification(notification)
        }
        .onDisappear {
            resetCopyFeedback()
        }
        .alert(L10n.tr("settings.general.autoTrash.alertTitle", fallback: "自动移到废纸篓"), isPresented: $showingTrashConfirmation) {
            Button(L10n.tr("common.cancel", fallback: "取消"), role: .cancel) { autoTrashOriginals = false }
            Button(L10n.tr("common.enable", fallback: "开启")) {
                confirmationSeen = true
                autoTrashOriginals = true
            }
        } message: {
            Text(L10n.tr("settings.general.autoTrash.alertBody", fallback: "压缩成功后，原图会移到系统废纸篓。你可以在结果窗口当前会话内撤销。"))
        }
    }

    private var outputDirectoryDisplayName: String {
        let name = URL(fileURLWithPath: fixedOutputDirectory).lastPathComponent
        return name.isEmpty ? fixedOutputDirectory : name
    }

    private var abbreviatedOutputDirectory: String {
        (fixedOutputDirectory as NSString).abbreviatingWithTildeInPath
    }

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            fixedOutputDirectory = url.path
        }
    }

    private func copyAIPrompt() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(LitheAIOnboardingPrompt.prompt(), forType: .string) else {
            return
        }

        copyFeedbackTask?.cancel()
        didCopyAIPrompt = true
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            didCopyAIPrompt = false
            copyFeedbackTask = nil
        }
    }

    private func resetCopyFeedback() {
        copyFeedbackTask?.cancel()
        copyFeedbackTask = nil
        didCopyAIPrompt = false
    }

    private var isFinderExtensionError: Bool {
        if case .error = finderExtensionState.status {
            return true
        }
        return false
    }

    private var finderExtensionNotice: String? {
        if let message = finderExtensionState.message {
            return message
        }
        switch finderExtensionState.status {
        case .enabled, .disabled, .notRegistered:
            return nil
        case .unavailable:
            return L10n.tr("settings.general.finder.unavailable", fallback: "当前构建未包含访达扩展插件。")
        case let .error(message):
            return L10n.fmt("settings.general.finder.statusError", fallback: "无法读取访达扩展状态：%@", message)
        }
    }
}

struct LitheResizeSettingsTab: View {
    var onLayoutChange: () -> Void = {}

    @AppStorage(LitheDefaults.resizeReminderWidthEnabled) private var reminderWidthEnabled = true
    @AppStorage(LitheDefaults.resizeReminderWidthPixels)
    private var reminderWidthPixels = ResizeReminderPreferences.defaultWidthThresholdPixels
    @AppStorage(LitheDefaults.resizeReminderHeightEnabled) private var reminderHeightEnabled = true
    @AppStorage(LitheDefaults.resizeReminderHeightPixels)
    private var reminderHeightPixels = ResizeReminderPreferences.defaultHeightThresholdPixels
    @AppStorage(LitheDefaults.resizeReminderFileSizeEnabled) private var reminderFileSizeEnabled = true
    @AppStorage(LitheDefaults.resizeReminderFileSizeMB)
    private var reminderFileSizeMB = ResizeReminderPreferences.defaultFileSizeThresholdMB
    @AppStorage(LitheDefaults.resizeQuickPresetsData) private var resizePresetsData = Data()

    @State private var widthThresholdText = ""
    @State private var heightThresholdText = ""
    @State private var fileSizeThresholdText = ""
    @State private var presets: [ResizePresetItem] = ResizePresetItem.defaults
    @State private var presetValueTexts: [UUID: String] = [:]
    @State private var draggedPresetID: UUID?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Toggle(L10n.tr("settings.resize.widthAtLeast", fallback: "宽度 (w) ≥"), isOn: $reminderWidthEnabled)
                        .toggleStyle(.checkbox)
                    Spacer()
                    TextField("", text: $widthThresholdText, prompt: Text("3000"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .disabled(!reminderWidthEnabled)
                        .onChange(of: widthThresholdText) { _, newValue in
                            if let parsed = Int(newValue.trimmingCharacters(in: .whitespacesAndNewlines)),
                               parsed >= ResizeReminderPreferences.minimumDimensionThresholdPixels,
                               parsed <= ResizeReminderPreferences.maximumDimensionThresholdPixels {
                                reminderWidthPixels = parsed
                            }
                        }
                        .onSubmit { commitWidthThreshold() }
                    Text("px")
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                        .opacity(reminderWidthEnabled ? 1 : 0.45)
                }

                HStack(spacing: 10) {
                    Toggle(L10n.tr("settings.resize.heightAtLeast", fallback: "高度 (h) ≥"), isOn: $reminderHeightEnabled)
                        .toggleStyle(.checkbox)
                    Spacer()
                    TextField("", text: $heightThresholdText, prompt: Text("3000"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .disabled(!reminderHeightEnabled)
                        .onChange(of: heightThresholdText) { _, newValue in
                            if let parsed = Int(newValue.trimmingCharacters(in: .whitespacesAndNewlines)),
                               parsed >= ResizeReminderPreferences.minimumDimensionThresholdPixels,
                               parsed <= ResizeReminderPreferences.maximumDimensionThresholdPixels {
                                reminderHeightPixels = parsed
                            }
                        }
                        .onSubmit { commitHeightThreshold() }
                    Text("px")
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                        .opacity(reminderHeightEnabled ? 1 : 0.45)
                }

                HStack(spacing: 10) {
                    Toggle(L10n.tr("settings.resize.fileSizeAtLeast", fallback: "文件体积 ≥"), isOn: $reminderFileSizeEnabled)
                        .toggleStyle(.checkbox)
                    Spacer()
                    TextField("", text: $fileSizeThresholdText, prompt: Text("2"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .disabled(!reminderFileSizeEnabled)
                        .onChange(of: fileSizeThresholdText) { _, newValue in
                            if let parsed = Double(newValue.trimmingCharacters(in: .whitespacesAndNewlines)),
                               parsed >= ResizeReminderPreferences.minimumFileSizeThresholdMB,
                               parsed <= ResizeReminderPreferences.maximumFileSizeThresholdMB {
                                reminderFileSizeMB = ResizeReminderPreferences.clampedFileSizeMB(parsed)
                            }
                        }
                        .onSubmit { commitFileSizeThreshold() }
                    Text("MB")
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                        .opacity(reminderFileSizeEnabled ? 1 : 0.45)
                }
            } header: {
                Text(L10n.tr("settings.resize.reminders.header", fallback: "尺寸提醒"))
            } footer: {
                Text(L10n.tr("settings.resize.reminders.footer", fallback: "满足任一条件时，在图片上直接显示尺寸，提醒你按需缩小。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section(L10n.tr("settings.resize.presets.header", fallback: "快捷选项")) {
                ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .frame(width: 16, height: 22)
                            .contentShape(Rectangle())
                            .help(L10n.tr("settings.resize.presets.dragHelp", fallback: "拖动调整顺序"))
                            .onDrag {
                                draggedPresetID = preset.id
                                return NSItemProvider(object: preset.id.uuidString as NSString)
                            }

                        Picker("", selection: Binding(
                            get: { preset.kind },
                            set: { updatePresetKind(id: preset.id, kind: $0) }
                        )) {
                            ForEach(ResizePresetKind.allCases, id: \.self) { kind in
                                Text(kind.displayName).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .frame(minWidth: 108, alignment: .leading)

                        TextField(
                            "",
                            text: Binding(
                                get: { presetValueTexts[preset.id] ?? "\(preset.value)" },
                                set: { updatePresetValueText(id: preset.id, text: $0) }
                            ),
                            prompt: Text("\(preset.kind.defaultValue)")
                        )
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 72)
                        .onSubmit { commitPresetValue(id: preset.id) }

                        Text(preset.kind.unitSymbol)
                            .foregroundStyle(.secondary)
                            .frame(width: 18, alignment: .leading)

                        Spacer()

                        HStack(spacing: 4) {
                            Button {
                                movePreset(from: index, by: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .frame(width: 14, height: 16)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(index == 0)
                            .help(L10n.tr("settings.resize.presets.moveUp", fallback: "上移"))
                            .accessibilityLabel(L10n.tr("settings.resize.presets.moveUp", fallback: "上移"))

                            Button {
                                movePreset(from: index, by: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 14, height: 16)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(index >= presets.count - 1)
                            .help(L10n.tr("settings.resize.presets.moveDown", fallback: "下移"))
                            .accessibilityLabel(L10n.tr("settings.resize.presets.moveDown", fallback: "下移"))

                            Button {
                                removePreset(id: preset.id)
                            } label: {
                                Image(systemName: "minus")
                                    .frame(width: 14, height: 16)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(presets.count <= ResizePresetItem.minimumCount)
                            .help(L10n.tr("settings.resize.presets.remove", fallback: "删除选项"))
                            .accessibilityLabel(L10n.tr("settings.resize.presets.remove", fallback: "删除选项"))
                        }
                    }
                    .opacity(draggedPresetID == preset.id ? 0.55 : 1)
                    .onDrop(
                        of: [.plainText],
                        delegate: ResizePresetDropDelegate(
                            targetID: preset.id,
                            presets: $presets,
                            draggedID: $draggedPresetID,
                            onReordered: { persistPresets() }
                        )
                    )
                }

                HStack {
                    Button {
                        addPreset()
                    } label: {
                        Label(L10n.tr("settings.resize.presets.add", fallback: "添加选项"), systemImage: "plus")
                    }
                    .controlSize(.small)
                    .disabled(presets.count >= ResizePresetItem.maximumCount)

                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loadEditableFields() }
        .onDisappear { commitAllEditableFields() }
        .onChange(of: presets.count) { _, _ in
            onLayoutChange()
        }
    }

    private func loadEditableFields() {
        widthThresholdText = "\(ResizeReminderPreferences.clampedDimension(reminderWidthPixels))"
        heightThresholdText = "\(ResizeReminderPreferences.clampedDimension(reminderHeightPixels))"
        fileSizeThresholdText = Self.formatFileSizeMB(
            ResizeReminderPreferences.clampedFileSizeMB(reminderFileSizeMB)
        )
        let loaded = LitheDefaults.decodeResizePresets(from: resizePresetsData)
        presets = loaded
        presetValueTexts = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, "\($0.value)") })
    }

    private func commitAllEditableFields() {
        commitWidthThreshold()
        commitHeightThreshold()
        commitFileSizeThreshold()
        for preset in presets {
            commitPresetValue(id: preset.id)
        }
    }

    private func commitWidthThreshold() {
        let parsed = Int(widthThresholdText.trimmingCharacters(in: .whitespacesAndNewlines))
            ?? reminderWidthPixels
        let clamped = ResizeReminderPreferences.clampedDimension(parsed)
        reminderWidthPixels = clamped
        widthThresholdText = "\(clamped)"
    }

    private func commitHeightThreshold() {
        let parsed = Int(heightThresholdText.trimmingCharacters(in: .whitespacesAndNewlines))
            ?? reminderHeightPixels
        let clamped = ResizeReminderPreferences.clampedDimension(parsed)
        reminderHeightPixels = clamped
        heightThresholdText = "\(clamped)"
    }

    private func commitFileSizeThreshold() {
        let parsed = Double(fileSizeThresholdText.trimmingCharacters(in: .whitespacesAndNewlines))
            ?? reminderFileSizeMB
        let clamped = ResizeReminderPreferences.clampedFileSizeMB(parsed)
        reminderFileSizeMB = clamped
        fileSizeThresholdText = Self.formatFileSizeMB(clamped)
    }

    private func updatePresetKind(id: UUID, kind: ResizePresetKind) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[index].kind = kind
        presets[index].value = kind.defaultValue
        presetValueTexts[id] = "\(kind.defaultValue)"
        persistPresets()
    }

    private func updatePresetValueText(id: UUID, text: String) {
        presetValueTexts[id] = text
        guard let index = presets.firstIndex(where: { $0.id == id }),
              let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let clamped = presets[index].kind.clampedValue(parsed)
        if clamped == parsed {
            presets[index].value = clamped
            persistPresets()
        }
    }

    private func commitPresetValue(id: UUID) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        let raw = presetValueTexts[id] ?? "\(presets[index].value)"
        let parsed = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? presets[index].value
        let clamped = presets[index].kind.clampedValue(parsed)
        presets[index].value = clamped
        presetValueTexts[id] = "\(clamped)"
        persistPresets()
    }

    private func addPreset() {
        guard presets.count < ResizePresetItem.maximumCount else { return }
        let suggestions: [(ResizePresetKind, Int)] = [
            (.maxWidth, 1_280),
            (.percentage, 25),
            (.maxHeight, 720),
            (.maxWidth, 2_560),
            (.percentage, 60),
            (.maxWidth, 800),
        ]
        let existingOptions = Set(presets.map(\.option))
        let chosen = suggestions.first { kind, value in
            !existingOptions.contains(ResizePresetItem(kind: kind, value: value).option)
        } ?? (.maxWidth, 1_280)
        let newItem = ResizePresetItem(kind: chosen.0, value: chosen.1)
        presets.append(newItem)
        presetValueTexts[newItem.id] = "\(newItem.value)"
        persistPresets()
    }

    private func movePreset(from index: Int, by offset: Int) {
        let destination = index + offset
        guard presets.indices.contains(index),
              presets.indices.contains(destination) else { return }
        withAnimation(.easeInOut(duration: 0.16)) {
            let item = presets.remove(at: index)
            presets.insert(item, at: destination)
        }
        persistPresets()
    }

    private func removePreset(id: UUID) {
        guard presets.count > ResizePresetItem.minimumCount else { return }
        presets.removeAll { $0.id == id }
        presetValueTexts.removeValue(forKey: id)
        persistPresets()
    }

    private func persistPresets() {
        resizePresetsData = LitheDefaults.encodeResizePresets(presets)
    }

    private static func formatFileSizeMB(_ value: Double) -> String {
        value.rounded() == value ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}

private struct ResizePresetDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var presets: [ResizePresetItem]
    @Binding var draggedID: UUID?
    let onReordered: () -> Void

    func dropEntered(info: DropInfo) {
        guard let draggedID,
              draggedID != targetID,
              let fromIndex = presets.firstIndex(where: { $0.id == draggedID }),
              let toIndex = presets.firstIndex(where: { $0.id == targetID }) else { return }
        withAnimation(.easeInOut(duration: 0.16)) {
            presets.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
        onReordered()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        return true
    }
}

struct LitheAboutSettingsTab: View {
    var onLayoutChange: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppUpdateService.automaticRemindersKey)
    private var automaticUpdateRemindersEnabled = true
    @ObservedObject private var updateService = AppUpdateService.shared
    @State private var showFeedbackOptions = false
    @State private var feedbackOpenErrorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                aboutAppIcon
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Lithe")
                        .font(.title2.weight(.semibold))
                    HStack(spacing: 4) {
                        Text(L10n.tr("settings.about.version", fallback: "版本"))
                        Text(verbatim: LitheAppVersion.currentString)
                            .monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 4)

            Form {
                Section(L10n.tr("settings.about.updates", fallback: "软件更新")) {
                    HStack(spacing: 8) {
                        Image(systemName: updateStatusSymbol)
                            .foregroundStyle(updateStatusColor)
                        Text(updateStatusText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(updateActionButtonTitle) {
                            updateService.checkForUpdatesInteractively()
                        }
                        .disabled(updateService.status == .checking)
                        .fixedSize()
                    }

                    if !updateService.usesSparkle, let release = updateService.availableRelease {
                        Button(L10n.tr("settings.about.updates.openGitHub", fallback: "前往 GitHub 更新")) {
                            NSWorkspace.shared.open(release.pageURL)
                        }
                    }

                    Toggle(L10n.tr("settings.about.updates.reminders", fallback: "更新提醒"), isOn: Binding(
                        get: { automaticUpdateRemindersEnabled },
                        set: { enabled in
                            automaticUpdateRemindersEnabled = enabled
                            updateService.setAutomaticRemindersEnabled(enabled)
                        }
                    ))

                    if updateService.usesSparkle {
                        Toggle(L10n.tr("settings.about.updates.autoDownload", fallback: "自动下载并准备更新"), isOn: Binding(
                            get: { updateService.automaticallyDownloadsUpdates },
                            set: { enabled in
                                updateService.setAutomaticallyDownloadsUpdates(enabled)
                            }
                        ))
                    }
                }

                Section(L10n.tr("settings.about.support", fallback: "支持与反馈")) {
                    Button {
                        showFeedbackOptions = true
                    } label: {
                        HStack {
                            Label(L10n.tr("settings.about.feedback", fallback: "问题反馈…"), systemImage: "exclamationmark.bubble")
                            Spacer()
                            Text(L10n.tr("settings.about.feedbackChannels", fallback: "邮件或 GitHub"))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Section(L10n.tr("settings.about.legal", fallback: "许可与声明")) {
                    LabeledContent(L10n.tr("settings.about.documents", fallback: "文档")) {
                        HStack(spacing: 8) {
                            Button(L10n.tr("settings.about.license", fallback: "查看许可证")) { openResource(name: "LICENSE", fileExtension: nil) }
                            Button(L10n.tr("settings.about.notices", fallback: "第三方声明")) {
                                openResource(name: "THIRD_PARTY_NOTICES", fileExtension: "md")
                            }
                        }
                    }
                    Text(L10n.tr("settings.about.warranty", fallback: "GPL-3.0-or-later · 本软件不提供任何担保"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: updateService.status) { _, _ in
            onLayoutChange()
        }
        .onChange(of: updateService.availableRelease) { _, _ in
            onLayoutChange()
        }
        .onChange(of: updateService.lastUpdateCheckDate) { _, _ in
            onLayoutChange()
        }
        .confirmationDialog(
            L10n.tr("settings.about.feedback.dialogTitle", fallback: "选择反馈方式"),
            isPresented: $showFeedbackOptions,
            titleVisibility: .visible
        ) {
            Button(L10n.tr("settings.about.feedback.email", fallback: "发送邮件")) { openFeedbackEmail() }
            Button(L10n.tr("settings.about.feedback.github", fallback: "提交 GitHub Issue")) { openGitHubFeedback() }
            Button(L10n.tr("common.cancel", fallback: "取消"), role: .cancel) {}
        } message: {
            Text(L10n.tr("settings.about.feedback.dialogMessage", fallback: "邮件适合不便公开的信息；GitHub Issue 适合公开追踪的问题和建议。"))
        }
        .alert(
            L10n.tr("settings.about.feedback.errorTitle", fallback: "无法打开反馈渠道"),
            isPresented: Binding(
                get: { feedbackOpenErrorMessage != nil },
                set: { if !$0 { feedbackOpenErrorMessage = nil } }
            )
        ) {
            Button(L10n.tr("common.ok", fallback: "好"), role: .cancel) {}
        } message: {
            Text(verbatim: feedbackOpenErrorMessage ?? "")
        }
    }

    private var updateActionButtonTitle: String {
        if updateService.status == .checking {
            return L10n.tr("settings.about.updates.checkingShort", fallback: "正在检查…")
        }
        if updateService.usesSparkle, updateService.availableRelease != nil {
            return L10n.tr("update.action.view", fallback: "查看更新")
        }
        return L10n.tr("settings.about.updates.check", fallback: "检查更新")
    }

    private var updateStatusText: String {
        switch updateService.status {
        case .idle:
            if let lastCheck = updateService.lastUpdateCheckDate {
                return L10n.fmt("settings.about.updates.lastChecked", fallback: "上次检查：%@", Self.formatLastCheckDate(lastCheck))
            }
            return L10n.tr("settings.about.updates.neverChecked", fallback: "尚未检查更新")
        case .checking:
            return L10n.tr("settings.about.updates.checking", fallback: "正在检查更新…")
        case .upToDate:
            if let lastCheck = updateService.lastUpdateCheckDate {
                return L10n.fmt("settings.about.updates.lastChecked", fallback: "上次检查：%@", Self.formatLastCheckDate(lastCheck))
            }
            return L10n.tr("settings.about.updates.upToDate", fallback: "已是最新版本")
        case .noStableRelease:
            return L10n.tr("settings.about.updates.noStableRelease", fallback: "当前没有稳定版本")
        case let .updateAvailable(version):
            return L10n.fmt("update.important.version", fallback: "发现新版本 %@", version.description)
        case let .manualFailure(message):
            return L10n.fmt("settings.about.updates.failed", fallback: "检查更新失败：%@", message)
        }
    }

    static func formatLastCheckDate(_ date: Date, locale: Locale = L10n.activeLocale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    private var updateStatusSymbol: String {
        switch updateService.status {
        case .updateAvailable: "arrow.up.circle.fill"
        case .manualFailure: "exclamationmark.triangle.fill"
        case .checking: "arrow.triangle.2.circlepath"
        default: "checkmark.circle.fill"
        }
    }

    private var updateStatusColor: Color {
        switch updateService.status {
        case .updateAvailable: .green
        case .manualFailure: .yellow
        case .checking: .secondary
        case .idle: updateService.lastUpdateCheckDate != nil ? .green : .secondary
        default: .green
        }
    }

    private func openFeedbackEmail() {
        let environment = FeedbackEnvironment.current(appVersion: LitheAppVersion.currentString)
        guard let url = FeedbackSupport.emailURL(for: environment),
              NSWorkspace.shared.open(url) else {
            feedbackOpenErrorMessage = L10n.fmt("settings.about.feedback.emailError", fallback: "无法打开邮件应用，请手动发送至 %@。", FeedbackSupport.recipient)
            return
        }
    }

    private func openGitHubFeedback() {
        guard NSWorkspace.shared.open(FeedbackSupport.githubIssueChooserURL) else {
            feedbackOpenErrorMessage = L10n.tr("settings.about.feedback.githubError", fallback: "无法打开 GitHub，请稍后重试。")
            return
        }
    }

    private func openResource(name: String, fileExtension: String?) {
        guard let url = Bundle.main.url(forResource: name, withExtension: fileExtension) else { return }
        NSWorkspace.shared.open(url)
    }

    @ViewBuilder
    private var aboutAppIcon: some View {
        if let cgImage = resolvedAppIconCGImage {
            Image(decorative: cgImage, scale: 2)
                .resizable()
                .interpolation(.high)
        } else {
            Image(nsImage: resolvedAppIconNSImage)
                .resizable()
                .interpolation(.high)
        }
    }

    private var resolvedAppIconNSImage: NSImage {
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app" {
            return NSImage(named: NSImage.applicationIconName)
                ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        }
        return NSApp?.applicationIconImage
            ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    private var resolvedAppIconCGImage: CGImage? {
        let icon = resolvedAppIconNSImage
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        var result: CGImage?
        let resolve = {
            var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
            result = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(resolve)
        } else {
            resolve()
        }
        return result
    }
}

@MainActor
final class LitheSettingsWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private let onClose: () -> Void
    private let navigation = LitheSettingsNavigation()
    private var hostingView: NSHostingView<LitheSettingsWindowContentView>!

    init(
        initialTab: LitheSettingsTab = .general,
        onClose: @escaping () -> Void
    ) {
        self.onClose = onClose
        self.navigation.selectedTab = initialTab
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: NSSize(width: 460, height: 260)),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        let hostingView = NSHostingView(
            rootView: LitheSettingsWindowContentView(
                navigation: navigation,
                onLayoutChange: { [weak self] in
                    self?.scheduleResizeToFit(animated: true)
                }
            )
        )
        hostingView.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = hostingView

        let container = NSView()
        container.addSubview(hostingView)
        window.contentView = container
        if let layoutGuide = window.contentLayoutGuide as? NSLayoutGuide {
            NSLayoutConstraint.activate([
                hostingView.leadingAnchor.constraint(equalTo: layoutGuide.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: layoutGuide.trailingAnchor),
                hostingView.topAnchor.constraint(equalTo: layoutGuide.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: layoutGuide.bottomAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                hostingView.topAnchor.constraint(equalTo: container.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }

        let toolbar = NSToolbar(identifier: "com.lithe.settings.toolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.selectedItemIdentifier = navigation.selectedTab.toolbarItemIdentifier

        window.toolbarStyle = .preference
        window.toolbar = toolbar
        window.title = navigation.selectedTab.title
        window.isReleasedWhenClosed = false
        window.delegate = self

        resizeWindowToFit(animated: false)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func selectTab(_ tab: LitheSettingsTab, animated: Bool = true) {
        guard navigation.selectedTab != tab else { return }
        navigation.selectedTab = tab
        window?.title = tab.title
        window?.toolbar?.selectedItemIdentifier = tab.toolbarItemIdentifier
        if animated {
            scheduleResizeToFit(animated: true)
        } else {
            resizeWindowToFit(animated: false)
        }
    }

    func windowWillClose(_ notification: Notification) { onClose() }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        LitheSettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        LitheSettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        LitheSettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = LitheSettingsTab.allCases.first(where: { $0.toolbarItemIdentifier == itemIdentifier }) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(selectToolbarTab(_:))
        return item
    }

    @objc private func selectToolbarTab(_ sender: NSToolbarItem) {
        guard let tab = LitheSettingsTab.allCases.first(where: {
            $0.toolbarItemIdentifier == sender.itemIdentifier
        }) else { return }
        selectTab(tab, animated: true)
    }

    private func scheduleResizeToFit(animated: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.resizeWindowToFit(animated: animated)
        }
    }

    func resizeWindowToFit(animated: Bool) {
        guard let window, let hostingView else { return }
        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let contentSize = NSSize(
            width: max(460, ceil(fitting.width)),
            height: max(120, ceil(fitting.height))
        )
        let chromeHeight = window.frame.height - window.contentLayoutRect.height
        let targetHeight = contentSize.height + chromeHeight
        let targetWidth = max(460, contentSize.width)
        var newFrame = window.frame
        newFrame.origin.y += newFrame.size.height - targetHeight
        newFrame.size = NSSize(width: targetWidth, height: targetHeight)
        window.setFrame(newFrame, display: true, animate: animated)
    }
}
