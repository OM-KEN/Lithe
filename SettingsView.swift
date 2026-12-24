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
        case .general: "通用"
        case .resize: "调整尺寸"
        case .about: "关于"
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
        return "请先阅读本机内置的 Lithe AI 接入指南 \"\(setupGuidePath)\"（如需查看最新客户端路径说明可补充参考 \(onlineSetupGuideURL)），并结合你当前运行的环境，帮我配置本机的 Lithe（可执行文件：\"\(cliPath)\"，Skill 文件：\"\(skillPath)\"），让你以后压缩或缩放本地 JPG/PNG 图片时直接调用它。"
    }
}

struct LitheGeneralSettingsTab: View {
    var onLayoutChange: () -> Void = {}

    @AppStorage(LitheDefaults.autoCopyResults) private var autoCopyResults = true
    @AppStorage(LitheDefaults.autoTrashOriginals) private var autoTrashOriginals = false
    @AppStorage(LitheDefaults.autoTrashConfirmationSeen) private var confirmationSeen = false
    @AppStorage(LitheDefaults.autoCloseInterval) private var autoCloseInterval = 10.0
    @AppStorage(LitheDefaults.fixedOutputDirectory) private var fixedOutputDirectory = ""
    @State private var showingTrashConfirmation = false
    @State private var didCopyAIPrompt = false
    @State private var copyFeedbackTask: Task<Void, Never>?
    @State private var finderExtensionStatus: FinderExtensionStatus = .notRegistered
    @State private var isUpdatingFinderExtension = false
    @State private var finderExtensionNeedsManualSetup = false
    @State private var finderExtensionMessage: String?

    var body: some View {
        Form {
            Section("完成后") {
                Toggle("把压缩结果复制到剪贴板", isOn: $autoCopyResults)
                Toggle("把原图移到废纸篓", isOn: Binding(
                    get: { autoTrashOriginals },
                    set: { value in
                        if value, !confirmationSeen {
                            showingTrashConfirmation = true
                        } else {
                            autoTrashOriginals = value
                        }
                    }
                ))
                Picker("结果窗口自动关闭", selection: $autoCloseInterval) {
                    Text("10 秒").tag(10.0)
                    Text("30 秒").tag(30.0)
                    Text("永不").tag(0.0)
                }
            }

            Section("输出位置") {
                LabeledContent("保存位置") {
                    Menu {
                        Button {
                            fixedOutputDirectory = ""
                        } label: {
                            HStack {
                                Text("与原图相同")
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
                        Button("选择文件夹…") { chooseOutputDirectory() }
                    } label: {
                        Label(
                            fixedOutputDirectory.isEmpty ? "与原图相同" : outputDirectoryDisplayName,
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
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([
                                URL(fileURLWithPath: fixedOutputDirectory, isDirectory: true)
                            ])
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                    }
                }
            }

            Section("访达") {
                Toggle(
                    "在右键菜单显示「用 Lithe 压缩」",
                    isOn: Binding(
                        get: { finderExtensionStatus.isEnabled },
                        set: { setFinderExtensionEnabled($0) }
                    )
                )
                .disabled(isUpdatingFinderExtension || finderExtensionStatus == .unavailable)

                if let finderExtensionNotice {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(finderExtensionNotice)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if finderExtensionNeedsManualSetup || isFinderExtensionError {
                            Button("打开系统设置…") {
                                FinderExtensionManager.shared.openSystemSettings()
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 12))
                        }
                    }
                }
            }

            Section("AI 与命令行") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Text("接入配置")
                        Spacer()
                        Button {
                            copyAIPrompt()
                        } label: {
                            Label(
                                didCopyAIPrompt ? "已复制" : "复制配置提示词",
                                systemImage: didCopyAIPrompt ? "checkmark" : "doc.on.doc"
                            )
                            .labelStyle(.titleAndIcon)
                        }
                        .fixedSize()
                        .help("复制包含当前 Lithe 路径的 AI 配置提示词")
                    }

                    Text("将提示词发送给 AI 助手，让它直接使用 Lithe。")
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
        .onChange(of: finderExtensionStatus) { _, _ in
            onLayoutChange()
        }
        .onChange(of: finderExtensionNeedsManualSetup) { _, _ in
            onLayoutChange()
        }
        .onChange(of: finderExtensionMessage) { _, _ in
            onLayoutChange()
        }
        .onAppear {
            refreshFinderExtensionStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshFinderExtensionStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: .litheFinderExtensionStatusDidChange)) { _ in
            refreshFinderExtensionStatus()
        }
        .onDisappear {
            resetCopyFeedback()
        }
        .alert("自动移到废纸篓", isPresented: $showingTrashConfirmation) {
            Button("取消", role: .cancel) { autoTrashOriginals = false }
            Button("开启") {
                confirmationSeen = true
                autoTrashOriginals = true
            }
        } message: {
            Text("压缩成功后，原图会移到系统废纸篓。你可以在结果窗口当前会话内撤销。")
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
        if case .error = finderExtensionStatus {
            return true
        }
        return false
    }

    private var finderExtensionNotice: String? {
        if let finderExtensionMessage {
            return finderExtensionMessage
        }
        switch finderExtensionStatus {
        case .enabled, .disabled, .notRegistered:
            return nil
        case .unavailable:
            return "当前构建未包含访达扩展插件。"
        case let .error(message):
            return "无法读取访达扩展状态：\(message)"
        }
    }

    private func refreshFinderExtensionStatus() {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = FinderExtensionManager.shared.currentStatus()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    finderExtensionStatus = status
                    if status.isEnabled {
                        finderExtensionNeedsManualSetup = false
                        finderExtensionMessage = nil
                    }
                }
            }
        }
    }

    private func setFinderExtensionEnabled(_ enabled: Bool) {
        guard !isUpdatingFinderExtension else { return }
        isUpdatingFinderExtension = true
        finderExtensionMessage = nil
        finderExtensionNeedsManualSetup = false
        UserDefaults.standard.set(true, forKey: LitheDefaults.finderExtensionPromptSeen)

        DispatchQueue.global(qos: .userInitiated).async {
            if enabled {
                let outcome = FinderExtensionManager.shared.enable()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        isUpdatingFinderExtension = false
                        switch outcome {
                        case .enabled:
                            finderExtensionStatus = .enabled
                            finderExtensionNeedsManualSetup = false
                            finderExtensionMessage = nil
                        case .needsManualEnablement:
                            finderExtensionStatus = .disabled
                            finderExtensionNeedsManualSetup = true
                            finderExtensionMessage = "未能自动开启，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动勾选 Lithe 访达扩展。"
                        case .unavailable:
                            finderExtensionStatus = .unavailable
                            finderExtensionNeedsManualSetup = false
                            finderExtensionMessage = nil
                        case let .failed(message):
                            finderExtensionStatus = .error(message)
                            finderExtensionNeedsManualSetup = true
                            finderExtensionMessage = "开启失败：\(message)"
                        }
                    }
                }
            } else {
                let status = FinderExtensionManager.shared.disable()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        isUpdatingFinderExtension = false
                        finderExtensionStatus = status
                        finderExtensionNeedsManualSetup = status.isEnabled
                        finderExtensionMessage = status.isEnabled
                            ? "未能自动关闭，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中取消勾选。"
                            : nil
                    }
                }
            }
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
                    Toggle("宽度 (w) ≥", isOn: $reminderWidthEnabled)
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
                    Toggle("高度 (h) ≥", isOn: $reminderHeightEnabled)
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
                    Toggle("文件体积 ≥", isOn: $reminderFileSizeEnabled)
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
                Text("尺寸提醒")
            } footer: {
                Text("满足任一条件时，在图片上直接显示尺寸，提醒你按需缩小。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("快捷选项") {
                ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .frame(width: 16, height: 22)
                            .contentShape(Rectangle())
                            .help("拖动调整顺序")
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
                        .frame(width: 108, alignment: .leading)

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
                            .help("上移")
                            .accessibilityLabel("上移")

                            Button {
                                movePreset(from: index, by: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .frame(width: 14, height: 16)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(index >= presets.count - 1)
                            .help("下移")
                            .accessibilityLabel("下移")

                            Button {
                                removePreset(id: preset.id)
                            } label: {
                                Image(systemName: "minus")
                                    .frame(width: 14, height: 16)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(presets.count <= ResizePresetItem.minimumCount)
                            .help("删除选项")
                            .accessibilityLabel("删除选项")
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
                        Label("添加选项", systemImage: "plus")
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
                        Text("版本")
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
                Section("软件更新") {
                    HStack(spacing: 8) {
                        Image(systemName: updateStatusSymbol)
                            .foregroundStyle(updateStatusColor)
                        Text(updateStatusText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(updateService.status == .checking ? "正在检查…" : "检查更新") {
                            updateService.checkManually()
                        }
                        .disabled(updateService.status == .checking)
                        .fixedSize()
                    }

                    if let release = updateService.availableRelease {
                        Button("前往 GitHub 更新") {
                            NSWorkspace.shared.open(release.pageURL)
                        }
                    }

                    Toggle("更新提醒", isOn: Binding(
                        get: { automaticUpdateRemindersEnabled },
                        set: { enabled in
                            automaticUpdateRemindersEnabled = enabled
                            updateService.setAutomaticRemindersEnabled(enabled)
                        }
                    ))
                }

                Section("支持与反馈") {
                    Button {
                        showFeedbackOptions = true
                    } label: {
                        HStack {
                            Label("问题反馈…", systemImage: "exclamationmark.bubble")
                            Spacer()
                            Text("邮件或 GitHub")
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Section("许可与声明") {
                    LabeledContent("文档") {
                        HStack(spacing: 8) {
                            Button("查看许可证") { openResource(name: "LICENSE", fileExtension: nil) }
                            Button("第三方声明") {
                                openResource(name: "THIRD_PARTY_NOTICES", fileExtension: "md")
                            }
                        }
                    }
                    Text("GPL-3.0-or-later · 本软件不提供任何担保")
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
        .confirmationDialog(
            "选择反馈方式",
            isPresented: $showFeedbackOptions,
            titleVisibility: .visible
        ) {
            Button("发送邮件") { openFeedbackEmail() }
            Button("提交 GitHub Issue") { openGitHubFeedback() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("邮件适合不便公开的信息；GitHub Issue 适合公开追踪的问题和建议。")
        }
        .alert(
            "无法打开反馈渠道",
            isPresented: Binding(
                get: { feedbackOpenErrorMessage != nil },
                set: { if !$0 { feedbackOpenErrorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: feedbackOpenErrorMessage ?? "")
        }
    }

    private var updateStatusText: String {
        switch updateService.status {
        case .idle:
            "尚未检查更新"
        case .checking:
            "正在检查更新…"
        case .upToDate:
            "已是最新版本"
        case .noStableRelease:
            "当前没有稳定版本"
        case let .updateAvailable(version):
            "发现新版本 \(version.description)"
        case let .manualFailure(message):
            "检查更新失败：\(message)"
        }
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
        case .checking, .idle: .secondary
        default: .green
        }
    }

    private func openFeedbackEmail() {
        let environment = FeedbackEnvironment.current(appVersion: LitheAppVersion.currentString)
        guard let url = FeedbackSupport.emailURL(for: environment),
              NSWorkspace.shared.open(url) else {
            feedbackOpenErrorMessage = "无法打开邮件应用，请手动发送至 \(FeedbackSupport.recipient)。"
            return
        }
    }

    private func openGitHubFeedback() {
        guard NSWorkspace.shared.open(FeedbackSupport.githubIssueChooserURL) else {
            feedbackOpenErrorMessage = "无法打开 GitHub，请稍后重试。"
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
