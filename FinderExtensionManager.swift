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

    static func duplicateBundlePaths(
        in output: String,
        bundleIdentifier: String,
        expectedBundlePath: String?
    ) -> [String] {
        guard let expectedBundlePath else { return [] }
        let normalizedExpected = URL(fileURLWithPath: expectedBundlePath).standardizedFileURL.path
        var seen: Set<String> = []
        return parseEntries(from: output, bundleIdentifier: bundleIdentifier).compactMap { entry in
            guard let path = entry.path else { return nil }
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
            guard normalized != normalizedExpected,
                  seen.insert(normalized).inserted else {
                return nil
            }
            return normalized
        }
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
    typealias PluginkitRunner = @Sendable ([String]) throws -> String

    static let shared = FinderExtensionManager()
    static let bundleIdentifier = "com.lithe.app.FinderSync"
    static let relativeBundlePath = "Contents/PlugIns/LitheFinderSync.appex"
    static let desiredEnabledKey = "finderExtensionDesiredEnabled"
    static let lastSyncedFingerprintKey = "finderExtensionLastSyncedFingerprint"
    static let statusUserInfoKey = "status"
    private static let pluginkitURL = URL(fileURLWithPath: "/usr/bin/pluginkit")

    private let toolRunner: ToolRunner
    private let appBundleURL: URL
    private let defaults: UserDefaults
    private let reloadDelay: TimeInterval
    private let customPluginkitRunner: PluginkitRunner?
    private let pluginkitQueue = DispatchQueue(
        label: "com.lithe.finderExtension.pluginkit",
        qos: .userInitiated
    )

    init(
        toolRunner: ToolRunner = ToolRunner(),
        appBundleURL: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        reloadDelay: TimeInterval = 0.35,
        pluginkitRunner: PluginkitRunner? = nil
    ) {
        self.toolRunner = toolRunner
        self.appBundleURL = appBundleURL
        self.defaults = defaults
        self.reloadDelay = reloadDelay
        self.customPluginkitRunner = pluginkitRunner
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

    func currentBundleFingerprint() -> String? {
        guard hasBundledExtension() else { return nil }
        let executableURL = bundledExtensionURL
            .appendingPathComponent("Contents/MacOS/LitheFinderSync")
        let infoURL = bundledExtensionURL
            .appendingPathComponent("Contents/Info.plist")
        let version: String
        if let info = NSDictionary(contentsOf: infoURL) as? [String: Any],
           let shortVersion = info["CFBundleShortVersionString"] as? String {
            let buildVersion = info["CFBundleVersion"] as? String ?? shortVersion
            version = "\(shortVersion)(\(buildVersion))"
        } else {
            version = "unknown"
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: executableURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let roundedMTime = Int64(mtime.rounded())
        return "\(bundledExtensionURL.path)|\(version)|\(size)|\(roundedMTime)"
    }

    func currentStatus() -> FinderExtensionStatus {
        pluginkitQueue.sync {
            currentStatusLocked()
        }
    }

    private func currentStatusLocked() -> FinderExtensionStatus {
        guard hasBundledExtension() else {
            return .unavailable
        }
        do {
            let output = try runPluginkit(["-m", "-A", "-D", "-v", "-i", Self.bundleIdentifier])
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
        pluginkitQueue.sync {
            guard hasBundledExtension() else {
                return .unavailable
            }
            let extensionPath = bundledExtensionURL.path
            var lastError: String?

            if let queryOutput = try? runPluginkit(["-m", "-A", "-D", "-v", "-i", Self.bundleIdentifier]) {
                unregisterDuplicatePaths(from: queryOutput)
            }

            do {
                _ = try runPluginkit(["-a", extensionPath])
            } catch {
                lastError = error.localizedDescription
            }

            do {
                _ = try runPluginkit(["-e", "use", "-i", Self.bundleIdentifier])
            } catch {
                lastError = error.localizedDescription
            }

            let verified = currentStatusLocked()
            if verified == .enabled {
                recordSyncedState(enabled: true)
            }
            postStatusDidChange(verified)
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
    }

    func disable() -> FinderExtensionStatus {
        pluginkitQueue.sync {
            guard hasBundledExtension() else {
                return .unavailable
            }
            _ = try? runPluginkit(["-e", "ignore", "-i", Self.bundleIdentifier])
            let verified = currentStatusLocked()
            if !verified.isEnabled {
                recordSyncedState(enabled: false)
            }
            postStatusDidChange(verified)
            return verified
        }
    }

    func reconcileOnLaunch(forceReload: Bool = false) -> FinderExtensionStatus {
        pluginkitQueue.sync {
            guard hasBundledExtension() else {
                return .unavailable
            }
            let queryOutput: String
            do {
                queryOutput = try runPluginkit(["-m", "-A", "-D", "-v", "-i", Self.bundleIdentifier])
            } catch {
                return .error(error.localizedDescription)
            }

            let preferredEntry = FinderExtensionStatusParser.preferredEntry(
                in: queryOutput,
                bundleIdentifier: Self.bundleIdentifier,
                expectedBundlePath: bundledExtensionURL.path
            )
            let status = FinderExtensionStatusParser.parse(
                output: queryOutput,
                bundleIdentifier: Self.bundleIdentifier,
                expectedBundlePath: bundledExtensionURL.path
            )
            let duplicates = FinderExtensionStatusParser.duplicateBundlePaths(
                in: queryOutput,
                bundleIdentifier: Self.bundleIdentifier,
                expectedBundlePath: bundledExtensionURL.path
            )

            if preferredEntry?.flag == "-" {
                defaults.set(false, forKey: Self.desiredEnabledKey)
                return .disabled
            }

            let wasDesiredEnabled = defaults.bool(forKey: Self.desiredEnabledKey)
            let isUnelectedOrSuperseded = preferredEntry == nil
                || preferredEntry?.flag == "?"
                || preferredEntry?.flag == "="
            let shouldEnsureEnabled = status == .enabled || (isUnelectedOrSuperseded && wasDesiredEnabled)
            guard shouldEnsureEnabled else {
                return status
            }

            let fingerprint = currentBundleFingerprint()
            let lastSyncedFingerprint = defaults.string(forKey: Self.lastSyncedFingerprintKey)
            let needsReload = forceReload
                || !duplicates.isEmpty
                || status != .enabled
                || fingerprint != lastSyncedFingerprint

            guard needsReload else {
                defaults.set(true, forKey: Self.desiredEnabledKey)
                return .enabled
            }

            _ = try? runPluginkit(["-e", "ignore", "-i", Self.bundleIdentifier])
            for duplicatePath in duplicates {
                _ = try? runPluginkit(["-r", duplicatePath])
            }
            if reloadDelay > 0 {
                Thread.sleep(forTimeInterval: reloadDelay)
            }
            _ = try? runPluginkit(["-a", bundledExtensionURL.path])
            _ = try? runPluginkit(["-e", "use", "-i", Self.bundleIdentifier])

            let verified = currentStatusLocked()
            if verified == .enabled {
                recordSyncedState(enabled: true, fingerprint: fingerprint)
            }
            postStatusDidChange(verified)
            return verified
        }
    }

    @MainActor
    func openSystemSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    private func runPluginkit(_ arguments: [String]) throws -> String {
        if let customPluginkitRunner {
            return try customPluginkitRunner(arguments)
        }
        let result = try toolRunner.run(
            executableURL: Self.pluginkitURL,
            arguments: arguments,
            timeout: 5
        )
        return String(decoding: result.standardOutput, as: UTF8.self)
    }

    private func unregisterDuplicatePaths(from output: String) {
        let duplicates = FinderExtensionStatusParser.duplicateBundlePaths(
            in: output,
            bundleIdentifier: Self.bundleIdentifier,
            expectedBundlePath: bundledExtensionURL.path
        )
        for duplicatePath in duplicates {
            _ = try? runPluginkit(["-r", duplicatePath])
        }
    }

    private func recordSyncedState(enabled: Bool, fingerprint: String? = nil) {
        defaults.set(enabled, forKey: Self.desiredEnabledKey)
        if enabled, let resolved = fingerprint ?? currentBundleFingerprint() {
            defaults.set(resolved, forKey: Self.lastSyncedFingerprintKey)
        }
    }

    private func postStatusDidChange(_ status: FinderExtensionStatus) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .litheFinderExtensionStatusDidChange,
                object: self,
                userInfo: [Self.statusUserInfoKey: status]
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
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var statusWaiters: [@MainActor (FinderExtensionStatus) -> Void] = []

    init(manager: FinderExtensionManager = .shared) {
        self.manager = manager
    }

    func refresh() {
        guard !isReconciling, !isUpdating, !isRefreshing else { return }
        isRefreshing = true
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let manager = self.manager
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let latest = manager.currentStatus()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isRefreshing = false
                    if self.refreshGeneration == generation {
                        self.applyRefreshedStatus(latest)
                    }
                    self.drainStatusWaiters(with: self.status)
                }
            }
        }
    }

    func refreshIfNeeded() {
        guard !isReconciling, !isUpdating, !isRefreshing, !hasLoadedInitialStatus else { return }
        refresh()
    }

    func awaitStatus(completion: @escaping @MainActor (FinderExtensionStatus) -> Void) {
        if isReconciling || isRefreshing {
            statusWaiters.append(completion)
            return
        }
        if hasLoadedInitialStatus && !isUpdating {
            completion(status)
            return
        }
        statusWaiters.append(completion)
        if !isUpdating {
            refresh()
        }
    }

    func handleStatusDidChangeNotification(_ notification: Notification) {
        guard !isUpdating, !isReconciling else { return }
        if let latest = notification.userInfo?[FinderExtensionManager.statusUserInfoKey] as? FinderExtensionStatus {
            applyRefreshedStatus(latest)
            return
        }
        refresh()
    }

    func reconcileOnLaunch(forceReload: Bool = false, completion: (@MainActor () -> Void)? = nil) {
        if isReconciling {
            if let completion {
                statusWaiters.append { _ in completion() }
            }
            return
        }
        isReconciling = true
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let manager = self.manager
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let latest = manager.reconcileOnLaunch(forceReload: forceReload)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else {
                        completion?()
                        return
                    }
                    self.isReconciling = false
                    if self.refreshGeneration == generation {
                        self.applyRefreshedStatus(latest)
                    }
                    let resolved = self.status
                    self.drainStatusWaiters(with: resolved)
                    completion?()
                }
            }
        }
    }

    private func drainStatusWaiters(with resolved: FinderExtensionStatus) {
        guard !statusWaiters.isEmpty else { return }
        let waiters = statusWaiters
        statusWaiters.removeAll()
        for waiter in waiters {
            waiter(resolved)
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
                            self.message = L10n.tr("finder.enable.manualHint", fallback: "未能自动开启，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动勾选 Lithe 访达扩展。")
                        case .unavailable:
                            self.status = .unavailable
                            self.needsManualSetup = false
                            self.message = nil
                        case let .failed(errorMessage):
                            self.status = .error(errorMessage)
                            self.needsManualSetup = true
                            self.message = L10n.fmt("finder.enable.failed", fallback: "开启失败：%@", errorMessage)
                        }
                        self.drainStatusWaiters(with: self.status)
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
                            ? L10n.tr("finder.disable.manualHint", fallback: "未能自动关闭，请在「系统设置 → 通用 → 登录项与扩展 → 访达」中取消勾选。")
                            : nil
                        self.drainStatusWaiters(with: self.status)
                    }
                }
            }
        }
    }
}
