import AppKit
import SwiftUI

struct LitheSettingsView: View {
    @AppStorage(LitheDefaults.autoCopyResults) private var autoCopyResults = true
    @AppStorage(LitheDefaults.autoTrashOriginals) private var autoTrashOriginals = false
    @AppStorage(LitheDefaults.autoTrashConfirmationSeen) private var confirmationSeen = false
    @AppStorage(LitheDefaults.autoCloseInterval) private var autoCloseInterval = 10.0
    @AppStorage(LitheDefaults.fixedOutputDirectory) private var fixedOutputDirectory = ""
    @State private var showingTrashConfirmation = false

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

            Section("关于") {
                LabeledContent("版本") {
                    Text(appVersion)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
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
        .frame(width: 460)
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

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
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

    private func openResource(name: String, fileExtension: String?) {
        guard let url = Bundle.main.url(forResource: name, withExtension: fileExtension) else { return }
        NSWorkspace.shared.open(url)
    }
}
