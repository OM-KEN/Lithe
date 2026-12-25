import AppKit
import FinderSync
import Foundation
import Observation

extension Notification.Name {
    static let litheFinderExtensionStatusDidChange = Notification.Name(
        "com.lithe.finderExtensionStatusDidChange"
    )
    static let litheFinderSyncCompress = Notification.Name(
        "com.lithe.app.finderSyncCompress"
    )
    static let litheFinderSyncReady = Notification.Name(
        "com.lithe.app.finderSyncReady"
    )
    static let litheFinderSyncAck = Notification.Name(
        "com.lithe.app.finderSyncAck"
    )
}

struct FinderExtensionHandoffPayload: Codable, Equatable, Sendable {
    let id: String
    let paths: [String]

    static func decode(from jsonString: String) -> FinderExtensionHandoffPayload? {
        guard let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Self.self, from: data),
              !payload.id.isEmpty else {
            return nil
        }
        let validPaths = payload.paths.filter { $0.hasPrefix("/") }
        guard !validPaths.isEmpty else { return nil }
        return FinderExtensionHandoffPayload(id: payload.id, paths: validPaths)
    }
}

enum FinderExtensionStatus: Equatable, Sendable {
    case enabled
    case disabled
    case notRegistered
    case unavailable
    case error(String)

    var isEnabled: Bool {
        self == .enabled
    }
}

enum FinderExtensionEnableOutcome: Equatable, Sendable {
    case enabled
    case needsManualEnablement(String?)
    case unavailable
    case failed(String)
}

struct FinderExtensionPluginEntry: Equatable, Sendable {
    let flag: Character
    let bundleIdentifier: String
    let version: String?
    let uuid: String?
    let path: String?
}

enum FinderExtensionStatusParser {
    static func parseEntries(
        from output: String,
        bundleIdentifier: String
    ) -> [FinderExtensionPluginEntry] {
        output
            .split(whereSeparator: \.isNewline)
            .compactMap { parseLine(String($0), bundleIdentifier: bundleIdentifier) }
    }

    static func preferredEntry(
        in output: String,
        bundleIdentifier: String,
        expectedBundlePath: String?
    ) -> FinderExtensionPluginEntry? {
        let entries = parseEntries(from: output, bundleIdentifier: bundleIdentifier)
        guard !entries.isEmpty else { return nil }

        if let expectedBundlePath {
            let normalizedExpected = URL(fileURLWithPath: expectedBundlePath).standardizedFileURL.path
            if let exact = entries.first(where: { entry in
                guard let path = entry.path else { return false }
                return URL(fileURLWithPath: path).standardizedFileURL.path == normalizedExpected
            }) {
                return exact
            }
        }

        if let active = entries.first(where: { $0.flag != "=" }) {
            return active
        }
        return entries.first
    }

    static func parse(
        output: String,
        bundleIdentifier: String,
        expectedBundlePath: String?
    ) -> FinderExtensionStatus {
        guard let entry = preferredEntry(
            in: output,
            bundleIdentifier: bundleIdentifier,
            expectedBundlePath: expectedBundlePath
        ) else {
            return .notRegistered
        }
        switch entry.flag {
        case "+":
            return .enabled
        case "-", "?", "!":
            return .disabled
        case "=":
            return .disabled
        default:
            return .disabled
        }
    }

    private static func parseLine(
        _ rawLine: String,
        bundleIdentifier: String
    ) -> FinderExtensionPluginEntry? {
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("(") else {
            return nil
        }

        let flag: Character
        let remainder: String
        let first = trimmed[trimmed.startIndex]
        if "+-!?=".contains(first),
           trimmed.count > 1,
           trimmed[trimmed.index(after: trimmed.startIndex)].isWhitespace {
            flag = first
            remainder = trimmed[trimmed.index(after: trimmed.startIndex)...]
                .trimmingCharacters(in: .whitespaces)
        } else {
            flag = "?"
            remainder = trimmed
        }

        let columns = remainder
            .split(separator: "\t", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let identifierColumn = columns.first, !identifierColumn.isEmpty else {
            return nil
        }

        let parsedIdentifier: String
        let version: String?
        if let openParen = identifierColumn.firstIndex(of: "("),
           identifierColumn.hasSuffix(")") {
            parsedIdentifier = String(identifierColumn[..<openParen])
            let versionStart = identifierColumn.index(after: openParen)
            let versionEnd = identifierColumn.index(before: identifierColumn.endIndex)
            version = versionStart <= versionEnd ? String(identifierColumn[versionStart..<versionEnd]) : nil
        } else {
            parsedIdentifier = identifierColumn
            version = nil
        }

        guard parsedIdentifier == bundleIdentifier else {
            return nil
        }

        let uuid = columns.count >= 2 && !columns[1].isEmpty ? columns[1] : nil
        let path: String?
        if let last = columns.last, last.hasPrefix("/") {
            path = last
        } else {
            path = nil
        }
        return FinderExtensionPluginEntry(
            flag: flag,
            bundleIdentifier: parsedIdentifier,
            version: version,
            uuid: uuid,
            path: path
        )
    }
}

final class FinderExtensionManager: @unchecked Sendable {
    static let shared = FinderExtensionManager()
    static let bundleIdentifier = "com.lithe.app.FinderSync"
    static let relativeBundlePath = "Contents/PlugIns/LitheFinderSync.appex"
    private static let pluginkitURL = URL(fileURLWithPath: "/usr/bin/pluginkit")

    private let toolRunner: ToolRunner
    private let appBundleURL: URL

    init(
        toolRunner: ToolRunner = ToolRunner(),
        appBundleURL: URL = Bundle.main.bundleURL
    ) {
        self.toolRunner = toolRunner
        self.appBundleURL = appBundleURL
    }

    var bundledExtensionURL: URL {
        appBundleURL
            .appendingPathComponent(Self.relativeBundlePath, isDirectory: true)
            .standardizedFileURL
    }

    func hasBundledExtension() -> Bool {
        var isDirectory = ObjCBool(false)
        return FileManager.default.fileExists(
            atPath: bundledExtensionURL.path,
            isDirectory: &isDirectory
        ) && isDirectory.boolValue
    }

    func currentStatus() -> FinderExtensionStatus {
        guard hasBundledExtension() else {
            return .unavailable
        }
        do {
            let result = try toolRunner.run(
                executableURL: Self.pluginkitURL,
                arguments: ["-m", "-A", "-D", "-v", "-i", Self.bundleIdentifier],
                timeout: 5
            )
            let output = String(decoding: result.standardOutput, as: UTF8.self)
            return FinderExtensionStatusParser.parse(
                output: output,
                bundleIdentifier: Self.bundleIdentifier,
                expectedBundlePath: bundledExtensionURL.path
            )
        } catch {
            return .error(error.localizedDescription)
        }
    }

    func enable() -> FinderExtensionEnableOutcome {
        guard hasBundledExtension() else {
            return .unavailable
        }
        let extensionPath = bundledExtensionURL.path
        var lastError: String?

        do {
            _ = try toolRunner.run(
                executableURL: Self.pluginkitURL,
                arguments: ["-a", extensionPath],
                timeout: 5
            )
        } catch {
            lastError = error.localizedDescription
        }

        do {
            _ = try toolRunner.run(
                executableURL: Self.pluginkitURL,
                arguments: ["-e", "use", "-i", Self.bundleIdentifier],
                timeout: 5
            )
        } catch {
            lastError = error.localizedDescription
        }

        let verified = currentStatus()
        postStatusDidChange()
        switch verified {
        case .enabled:
            return .enabled
        case .disabled, .notRegistered:
            return .needsManualEnablement(lastError)
        case .unavailable:
            return .unavailable
        case let .error(message):
            return .failed(message)
        }
    }

    func disable() -> FinderExtensionStatus {
        guard hasBundledExtension() else {
            return .unavailable
        }
        _ = try? toolRunner.run(
            executableURL: Self.pluginkitURL,
            arguments: ["-e", "ignore", "-i", Self.bundleIdentifier],
            timeout: 5
        )
        let verified = currentStatus()
        postStatusDidChange()
        return verified
    }

    @MainActor
    func openSystemSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    private func postStatusDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .litheFinderExtensionStatusDidChange,
                object: nil
            )
        }
    }
}

@Observable
@MainActor
final class FinderExtensionState {
    static let shared = FinderExtensionState()

    private(set) var status: FinderExtensionStatus = .notRegistered
    private(set) var hasLoadedInitialStatus = false
    private(set) var isUpdating = false
    private(set) var needsManualSetup = false
    private(set) var message: String?

    @ObservationIgnored private let manager: FinderExtensionManager
    @ObservationIgnored private var refreshGeneration = 0

    init(manager: FinderExtensionManager = .shared) {
        self.manager = manager
    }

    func refresh() {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let manager = self.manager
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let latest = manager.currentStatus()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.refreshGeneration == generation else { return }
                    self.applyRefreshedStatus(latest)
                }
            }
        }
    }

    func applyRefreshedStatus(_ latest: FinderExtensionStatus) {
        if status != latest {
            status = latest
        }
        if latest.isEnabled {
            if needsManualSetup { needsManualSetup = false }
            if message != nil { message = nil }
        }
        if !hasLoadedInitialStatus {
            hasLoadedInitialStatus = true
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard !isUpdating else { return }
        refreshGeneration &+= 1
        isUpdating = true
        message = nil
        needsManualSetup = false
        UserDefaults.standard.set(true, forKey: LitheDefaults.finderExtensionPromptSeen)

        let manager = self.manager
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if enabled {
                let outcome = manager.enable()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isUpdating = false
                        self.hasLoadedInitialStatus = true
                        switch outcome {
                        case .enabled:
                            self.status = .enabled
                            self.needsManualSetup = false
                            self.message = nil
                        case .needsManualEnablement:
                            self.status = .disabled
                            self.needsManualSetup = true
                            self.message = "未能自动开启，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动勾选 Lithe 访达扩展。"
                        case .unavailable:
                            self.status = .unavailable
                            self.needsManualSetup = false
                            self.message = nil
                        case let .failed(errorMessage):
                            self.status = .error(errorMessage)
                            self.needsManualSetup = true
                            self.message = "开启失败：\(errorMessage)"
                        }
                    }
                }
            } else {
                let latest = manager.disable()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.isUpdating = false
                        self.hasLoadedInitialStatus = true
                        self.status = latest
                        self.needsManualSetup = latest.isEnabled
                        self.message = latest.isEnabled
                            ? "未能自动关闭，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中取消勾选。"
                            : nil
                    }
                }
            }
        }
    }
}
