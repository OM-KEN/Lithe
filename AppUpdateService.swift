import AppKit
import Combine
import Foundation
import Sparkle

enum LitheAppVersion {
    static var currentString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    static var current: SemanticVersion? {
        SemanticVersion(tag: currentString)
    }
}

enum AppUpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case noStableRelease
    case updateAvailable(SemanticVersion)
    case manualFailure(String)
}

@MainActor
final class AppUpdateService: ObservableObject {
    static let shared = AppUpdateService(useSparkleIfConfigured: true)

    nonisolated static let automaticRemindersKey = "automaticUpdateRemindersEnabled"
    nonisolated static let sparkleLastCheckTimeKey = "SULastCheckTime"
    nonisolated static let sparkleRelaunchWindowSeconds: TimeInterval = 60
    private static let pendingRelaunchSourceVersionKey = "appUpdatePendingRelaunchSourceVersion"
    private static let pendingRelaunchTimestampKey = "appUpdatePendingRelaunchTimestamp"
    private static let lastSuccessfulCheckKey = "appUpdateLastSuccessfulCheck"
    private static let lastFailedCheckKey = "appUpdateLastFailedCheck"
    private static let cachedReleaseVersionKey = "appUpdateCachedReleaseVersion"
    private static let cachedReleaseURLKey = "appUpdateCachedReleaseURL"
    private static let cachedReleaseImportantKey = "appUpdateCachedReleaseIsImportant"
    private static let cachedReleaseNotesKey = "appUpdateCachedReleaseNotes"
    private static let lastImportantPromptVersionKey = "appUpdateLastImportantPromptVersion"
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/OM-KEN/Lithe/releases/latest"
    )!

    @Published private(set) var status: AppUpdateStatus = .idle
    @Published private(set) var availableRelease: AppRelease?
    @Published private(set) var automaticRemindersEnabled: Bool
    @Published private(set) var automaticallyDownloadsUpdates: Bool = false
    @Published private(set) var lastUpdateCheckDate: Date?
    @Published private(set) var hasActiveUpdateUI: Bool = false

    let usesSparkle: Bool

    private var sparkleController: SPUStandardUpdaterController?
    private var sparkleDelegate: SparkleBridgeDelegate?
    private var sparkleStarted = false
    private var isSparkleSessionActive = false
    private var isSparkleModalActive = false
    private var activeObserver: NSObjectProtocol?
    private var dataTask: URLSessionDataTask?
    private var activeCheckIsManual = false
    private var checkGeneration = 0
    private let defaults: UserDefaults
    private let session: URLSession
    private let calendar: Calendar
    private let nowProvider: () -> Date
    private let currentVersionProvider: () -> SemanticVersion?
    private var importantUpdatePresenter: ((AppRelease) -> Bool)?
    private var canRelaunchNowProvider: (() -> Bool)?
    private var onUpdateUIStateChanged: ((Bool) -> Void)?

    var showsUpdateIndicator: Bool {
        automaticRemindersEnabled && availableRelease != nil
    }

    init(
        defaults: UserDefaults = .standard,
        session: URLSession = .shared,
        calendar: Calendar = .current,
        nowProvider: @escaping () -> Date = Date.init,
        currentVersionProvider: @escaping () -> SemanticVersion? = { LitheAppVersion.current },
        useSparkleIfConfigured: Bool = false
    ) {
        self.defaults = defaults
        self.session = session
        self.calendar = calendar
        self.nowProvider = nowProvider
        self.currentVersionProvider = currentVersionProvider
        self.usesSparkle = useSparkleIfConfigured && SparkleConfiguration.from(bundle: .main) != nil
        defaults.register(defaults: [Self.automaticRemindersKey: true])
        automaticRemindersEnabled = defaults.object(forKey: Self.automaticRemindersKey) as? Bool ?? true
        lastUpdateCheckDate = defaults.object(forKey: Self.sparkleLastCheckTimeKey) as? Date
            ?? defaults.object(forKey: Self.lastSuccessfulCheckKey) as? Date
        restoreCachedRelease()
    }

    func installImportantUpdatePresenter(_ presenter: @escaping (AppRelease) -> Bool) {
        importantUpdatePresenter = presenter
    }

    func configureUpdateEnvironment(
        canRelaunchNow: @escaping () -> Bool,
        onUpdateUIStateChanged: @escaping (Bool) -> Void
    ) {
        canRelaunchNowProvider = canRelaunchNow
        self.onUpdateUIStateChanged = onUpdateUIStateChanged
    }

    func markPendingSparkleRelaunch() {
        guard let currentVersion = currentVersionProvider() else { return }
        defaults.set(currentVersion.description, forKey: Self.pendingRelaunchSourceVersionKey)
        defaults.set(nowProvider().timeIntervalSince1970, forKey: Self.pendingRelaunchTimestampKey)
    }

    @discardableResult
    func consumePendingSparkleRelaunch() -> Bool {
        let sourceVersionString = defaults.string(forKey: Self.pendingRelaunchSourceVersionKey)
        let timestamp = defaults.object(forKey: Self.pendingRelaunchTimestampKey) as? Double
        defaults.removeObject(forKey: Self.pendingRelaunchSourceVersionKey)
        defaults.removeObject(forKey: Self.pendingRelaunchTimestampKey)

        guard let sourceVersionString,
              let timestamp,
              let sourceVersion = SemanticVersion(tag: sourceVersionString),
              let currentVersion = currentVersionProvider(),
              currentVersion > sourceVersion else {
            return false
        }
        let elapsed = nowProvider().timeIntervalSince1970 - timestamp
        return elapsed >= 0 && elapsed <= Self.sparkleRelaunchWindowSeconds
    }

    func startAutomaticChecks() {
        if usesSparkle {
            ensureSparkleStarted()
            if let updater = sparkleController?.updater {
                updater.automaticallyChecksForUpdates = automaticRemindersEnabled
                automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
            }
            return
        }
        guard automaticRemindersEnabled else { return }
        installAutomaticTriggersIfNeeded()
        presentImportantUpdateIfNeeded()
        checkAutomaticallyIfDue()
    }

    func setAutomaticRemindersEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.automaticRemindersKey)
        automaticRemindersEnabled = enabled
        if usesSparkle {
            ensureSparkleStarted()
            sparkleController?.updater.automaticallyChecksForUpdates = enabled
            return
        }
        if enabled {
            installAutomaticTriggersIfNeeded()
            presentImportantUpdateIfNeeded()
            checkAutomaticallyIfDue()
        } else {
            removeAutomaticObserver()
            if !activeCheckIsManual {
                checkGeneration += 1
                dataTask?.cancel()
                dataTask = nil
            }
        }
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        automaticallyDownloadsUpdates = enabled
        guard usesSparkle else { return }
        ensureSparkleStarted()
        sparkleController?.updater.automaticallyDownloadsUpdates = enabled
    }

    func checkForUpdatesInteractively() {
        if usesSparkle {
            ensureSparkleStarted()
            NSApp.activate(ignoringOtherApps: true)
            setSparkleSessionActive(true)
            sparkleController?.checkForUpdates(nil)
            return
        }
        checkManually()
    }

    func checkManually() {
        if usesSparkle {
            checkForUpdatesInteractively()
            return
        }
        performCheck(manual: true)
    }

    private func ensureSparkleStarted() {
        guard usesSparkle else { return }
        if sparkleController == nil {
            let delegate = SparkleBridgeDelegate(service: self)
            let controller = SPUStandardUpdaterController(
                startingUpdater: false,
                updaterDelegate: delegate,
                userDriverDelegate: delegate
            )
            sparkleDelegate = delegate
            sparkleController = controller
        }
        guard !sparkleStarted, let controller = sparkleController else { return }
        sparkleStarted = true
        controller.updater.automaticallyChecksForUpdates = automaticRemindersEnabled
        automaticallyDownloadsUpdates = controller.updater.automaticallyDownloadsUpdates
        refreshLastUpdateCheckDate()
        controller.startUpdater()
    }

    fileprivate func refreshLastUpdateCheckDate() {
        let latest = sparkleController?.updater.lastUpdateCheckDate
            ?? (defaults.object(forKey: Self.sparkleLastCheckTimeKey) as? Date)
            ?? (defaults.object(forKey: Self.lastSuccessfulCheckKey) as? Date)
        if lastUpdateCheckDate != latest {
            lastUpdateCheckDate = latest
        }
    }

    fileprivate func handleSparkleFoundUpdate(_ item: SUAppcastItem) {
        let versionString = item.displayVersionString.isEmpty ? item.versionString : item.displayVersionString
        let parsedVersion = SemanticVersion(tag: versionString) ?? SemanticVersion(tag: item.versionString)
        guard let version = parsedVersion else { return }
        let pageURL: URL
        if let infoURL = item.infoURL,
           infoURL.scheme?.lowercased() == "https",
           infoURL.host?.lowercased() == "github.com" {
            pageURL = infoURL
        } else {
            pageURL = URL(string: "https://github.com/OM-KEN/Lithe/releases/tag/v\(version.description)")
                ?? AppRelease.defaultReleasesPageURL
        }
        let release = AppRelease(
            version: version,
            pageURL: pageURL,
            isImportantUpdate: item.isCriticalUpdate,
            releaseNotes: item.itemDescription ?? ""
        )
        availableRelease = release
        cacheRelease(release)
        status = .updateAvailable(version)
        if let updater = sparkleController?.updater {
            automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
        }
        refreshLastUpdateCheckDate()
    }

    fileprivate func handleSparkleDidNotFindUpdate() {
        availableRelease = nil
        status = .upToDate
        clearCachedRelease()
        refreshLastUpdateCheckDate()
    }

    fileprivate func handleSparklePrepareForInstall(_ item: SUAppcastItem?) {
        if FinderExtensionManager.shared.currentStatus().isEnabled {
            defaults.set(true, forKey: FinderExtensionManager.desiredEnabledKey)
        }
    }

    fileprivate func canRelaunchForSparkleNow() -> Bool {
        canRelaunchNowProvider?() ?? true
    }

    fileprivate func setSparkleSessionActive(_ active: Bool) {
        isSparkleSessionActive = active
        if let updater = sparkleController?.updater {
            automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
        }
        refreshLastUpdateCheckDate()
        updateActiveUIState()
    }

    fileprivate func setSparkleModalActive(_ active: Bool) {
        isSparkleModalActive = active
        updateActiveUIState()
    }

    private func updateActiveUIState() {
        let active = isSparkleSessionActive || isSparkleModalActive
        guard hasActiveUpdateUI != active else { return }
        hasActiveUpdateUI = active
        onUpdateUIStateChanged?(active)
    }

    private func installAutomaticTriggersIfNeeded() {
        guard activeObserver == nil else { return }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkAutomaticallyIfDue()
            }
        }
    }

    private func removeAutomaticObserver() {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
    }

    private func checkAutomaticallyIfDue() {
        guard automaticRemindersEnabled, dataTask == nil else { return }
        let schedule = loadSchedule()
        guard schedule.shouldRunAutomaticCheck(
            at: nowProvider(),
            enabled: true,
            calendar: calendar
        ) else { return }
        performCheck(manual: false)
    }

    private func performCheck(manual: Bool) {
        if let dataTask {
            guard manual else { return }
            checkGeneration += 1
            dataTask.cancel()
            self.dataTask = nil
        }
        if manual {
            status = .checking
        } else if !automaticRemindersEnabled {
            return
        }
        activeCheckIsManual = manual
        checkGeneration += 1
        let generation = checkGeneration

        var request = URLRequest(url: Self.latestReleaseURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Lithe/\(LitheAppVersion.currentString)", forHTTPHeaderField: "User-Agent")

        dataTask = session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.finishCheck(
                        data: data,
                        response: response,
                        error: error,
                        manual: manual,
                        generation: generation
                    )
                }
            }
        }
        dataTask?.resume()
    }

    private func finishCheck(
        data: Data?,
        response: URLResponse?,
        error: Error?,
        manual: Bool,
        generation: Int
    ) {
        guard generation == checkGeneration else { return }
        dataTask = nil
        activeCheckIsManual = false

        if let error {
            recordSchedule(.failure)
            if manual { status = .manualFailure(error.localizedDescription) }
            return
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            recordSchedule(.failure)
            if manual { status = .manualFailure(L10n.tr("update.error.invalidResponse", fallback: "无效的服务器响应")) }
            return
        }

        switch LatestReleaseParser.parse(statusCode: httpResponse.statusCode, data: data ?? Data()) {
        case .noStableRelease:
            recordSchedule(.noStableRelease)
            availableRelease = nil
            status = .noStableRelease
            clearCachedRelease()

        case .failure:
            recordSchedule(.failure)
            if manual {
                status = .manualFailure(L10n.tr("update.error.unreadable", fallback: "无法读取更新信息"))
            }

        case let .release(release):
            recordSchedule(.success)
            guard let currentVersion = currentVersionProvider() else {
                if manual { status = .manualFailure(L10n.tr("update.error.invalidVersion", fallback: "当前版本号无效")) }
                return
            }
            if release.version > currentVersion {
                availableRelease = release
                cacheRelease(release)
                status = .updateAvailable(release.version)
                if !manual, automaticRemindersEnabled {
                    presentImportantUpdateIfNeeded()
                }
            } else {
                availableRelease = nil
                status = .upToDate
                clearCachedRelease()
            }
        }
    }

    private func loadSchedule() -> AppUpdateSchedule {
        AppUpdateSchedule(
            lastSuccessfulCheck: defaults.object(forKey: Self.lastSuccessfulCheckKey) as? Date,
            lastFailedCheck: defaults.object(forKey: Self.lastFailedCheckKey) as? Date
        )
    }

    private func recordSchedule(_ outcome: AppUpdateCheckOutcome) {
        var schedule = loadSchedule()
        schedule.record(outcome, at: nowProvider())
        defaults.set(schedule.lastSuccessfulCheck, forKey: Self.lastSuccessfulCheckKey)
        defaults.set(schedule.lastFailedCheck, forKey: Self.lastFailedCheckKey)
        if let lastSuccessfulCheck = schedule.lastSuccessfulCheck {
            lastUpdateCheckDate = lastSuccessfulCheck
        }
    }

    private func restoreCachedRelease() {
        guard let versionString = defaults.string(forKey: Self.cachedReleaseVersionKey),
              let version = SemanticVersion(tag: versionString),
              let urlString = defaults.string(forKey: Self.cachedReleaseURLKey),
              let pageURL = URL(string: urlString),
              let currentVersion = currentVersionProvider() else {
            clearCachedRelease()
            return
        }
        let release = AppRelease(
            version: version,
            pageURL: pageURL,
            isImportantUpdate: defaults.bool(forKey: Self.cachedReleaseImportantKey),
            releaseNotes: defaults.string(forKey: Self.cachedReleaseNotesKey) ?? ""
        )
        guard release.hasTrustedPageURL else {
            clearCachedRelease()
            return
        }
        if version > currentVersion {
            availableRelease = release
            status = .updateAvailable(version)
        } else {
            availableRelease = nil
            status = .upToDate
            clearCachedRelease()
        }
    }

    private func cacheRelease(_ release: AppRelease) {
        guard release.hasTrustedPageURL else { return }
        defaults.set(release.version.description, forKey: Self.cachedReleaseVersionKey)
        defaults.set(release.pageURL.absoluteString, forKey: Self.cachedReleaseURLKey)
        defaults.set(release.isImportantUpdate, forKey: Self.cachedReleaseImportantKey)
        defaults.set(release.releaseNotes, forKey: Self.cachedReleaseNotesKey)
    }

    private func clearCachedRelease() {
        defaults.removeObject(forKey: Self.cachedReleaseVersionKey)
        defaults.removeObject(forKey: Self.cachedReleaseURLKey)
        defaults.removeObject(forKey: Self.cachedReleaseImportantKey)
        defaults.removeObject(forKey: Self.cachedReleaseNotesKey)
    }

    private func presentImportantUpdateIfNeeded() {
        guard automaticRemindersEnabled,
              let release = availableRelease, release.isImportantUpdate,
              let currentVersion = currentVersionProvider(), release.version > currentVersion,
              let presenter = importantUpdatePresenter else { return }
        if let displayedVersionString = defaults.string(forKey: Self.lastImportantPromptVersionKey),
           let displayedVersion = SemanticVersion(tag: displayedVersionString),
           release.version <= displayedVersion { return }
        guard presenter(release) else { return }
        defaults.set(release.version.description, forKey: Self.lastImportantPromptVersionKey)
    }

    func stopForTesting() {
        checkGeneration += 1
        dataTask?.cancel()
        dataTask = nil
        removeAutomaticObserver()
    }
}

@MainActor
private final class SparkleBridgeDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private weak var service: AppUpdateService?
    private var postponedRelaunchTimer: Timer?

    init(service: AppUpdateService) {
        self.service = service
        super.init()
    }

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool {
        false
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        MainActor.assumeIsolated {
            service?.handleSparkleFoundUpdate(item)
        }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        MainActor.assumeIsolated {
            service?.handleSparkleDidNotFindUpdate()
        }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        MainActor.assumeIsolated {
            service?.handleSparkleDidNotFindUpdate()
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        MainActor.assumeIsolated {
            service?.handleSparklePrepareForInstall(item)
        }
    }

    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        MainActor.assumeIsolated {
            service?.handleSparklePrepareForInstall(nil)
            service?.markPendingSparkleRelaunch()
        }
    }

    nonisolated func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        MainActor.assumeIsolated {
            service?.handleSparklePrepareForInstall(item)
            return false
        }
    }

    nonisolated func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        MainActor.assumeIsolated {
            service?.handleSparklePrepareForInstall(item)
            guard let service, !service.canRelaunchForSparkleNow() else {
                return false
            }
            postponedRelaunchTimer?.invalidate()
            postponedRelaunchTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
                Task { @MainActor [weak self] in
                    guard let self else {
                        timer.invalidate()
                        return
                    }
                    if self.service?.canRelaunchForSparkleNow() != false {
                        timer.invalidate()
                        self.postponedRelaunchTimer = nil
                        installHandler()
                    }
                }
            }
            return true
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        MainActor.assumeIsolated {
            service?.setSparkleSessionActive(false)
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        MainActor.assumeIsolated {
            service?.setSparkleSessionActive(false)
        }
    }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        update.isCriticalUpdate
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        MainActor.assumeIsolated {
            service?.handleSparkleFoundUpdate(update)
            if handleShowingUpdate {
                NSApp.activate(ignoringOtherApps: true)
                service?.setSparkleSessionActive(true)
            }
        }
    }

    nonisolated func standardUserDriverWillShowModalAlert() {
        MainActor.assumeIsolated {
            NSApp.activate(ignoringOtherApps: true)
            service?.setSparkleModalActive(true)
        }
    }

    nonisolated func standardUserDriverDidShowModalAlert() {
        MainActor.assumeIsolated {
            service?.setSparkleModalActive(false)
        }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            service?.setSparkleSessionActive(false)
        }
    }
}
