import AppKit
import SwiftUI

@main
struct LitheApp: App {
    @NSApplicationDelegateAdaptor(LitheAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            LitheSettingsView()
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class LitheAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: SessionCoordinator?
    private var pendingURLs: [URL] = []
    private var settingsController: LitheSettingsWindowController?
    private var importantUpdateController: ImportantUpdateWindowController?
    private var isCheckingFinderExtensionPrompt = false
    private var isPresentingFinderExtensionPrompt = false
    private var finderHandoffObserver: NSObjectProtocol?
    private var handledFinderRequestIDs: Set<String> = []
    private var handledFinderRequestOrder: [String] = []
    private var didReceiveFinderHandoff = false
    private var shouldOpenAboutAfterSparkleRelaunch = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        LitheDefaults.register()
        CompressionMetalResources.warmUpInBackground()
        LitheLogoMarkLoader.warmUpInBackground()
        shouldOpenAboutAfterSparkleRelaunch = AppUpdateService.shared.consumePendingSparkleRelaunch()
        FinderExtensionState.shared.reconcileOnLaunch(forceReload: shouldOpenAboutAfterSparkleRelaunch)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerFinderHandoffObserver()
        do {
            let coordinator = try SessionCoordinator(
                onOpenSettings: { [weak self] in
                    self?.showSettings()
                },
                onOpenAbout: { [weak self] in
                    self?.showSettings(tab: .about)
                }
            )
            self.coordinator = coordinator
            let activeSessionRoot = coordinator.fileStore.rootURL
            DispatchQueue.global(qos: .utility).async {
                SessionFileStore.cleanAbandonedSessions(
                    excludingSessionURL: activeSessionRoot,
                    requireSessionLock: true,
                    minimumAge: 0,
                    legacyLocklessMinimumAge: 600
                )
            }
            let importantUpdateController = ImportantUpdateWindowController(onClose: { [weak self] in
                guard let self else { return }
                self.coordinator?.setImportantUpdateWindowOpen(false)
                self.terminateIfIdle()
            })
            self.importantUpdateController = importantUpdateController
            AppUpdateService.shared.installImportantUpdatePresenter { [weak self, weak importantUpdateController] release in
                guard let self, let importantUpdateController else { return false }
                let shown = importantUpdateController.show(release)
                if shown {
                    self.coordinator?.setImportantUpdateWindowOpen(true)
                }
                return shown
            }
            AppUpdateService.shared.configureUpdateEnvironment(
                canRelaunchNow: { [weak self] in
                    self?.coordinator?.hasInFlightWork != true
                },
                onUpdateUIStateChanged: { [weak self] isActive in
                    if !isActive {
                        self?.terminateIfIdle()
                    }
                }
            )
            AppUpdateService.shared.startAutomaticChecks()
            if !pendingURLs.isEmpty {
                coordinator.receive(urls: pendingURLs)
                pendingURLs.removeAll()
            } else {
                DistributedNotificationCenter.default().postNotificationName(
                    .litheFinderSyncReady,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self,
                          !self.didReceiveFinderHandoff,
                          self.coordinator?.hasActiveSession != true else { return }
                    let initialTab: LitheSettingsTab? = self.shouldOpenAboutAfterSparkleRelaunch ? .about : nil
                    self.shouldOpenAboutAfterSparkleRelaunch = false
                    self.showSettings(tab: initialTab)
                }
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let coordinator {
            coordinator.receive(urls: urls)
            settingsController?.close()
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let finderHandoffObserver {
            DistributedNotificationCenter.default().removeObserver(finderHandoffObserver)
            self.finderHandoffObserver = nil
        }
        coordinator?.prepareForTermination()
        return .terminateNow
    }

    private func registerFinderHandoffObserver() {
        guard finderHandoffObserver == nil else { return }
        finderHandoffObserver = DistributedNotificationCenter.default().addObserver(
            forName: .litheFinderSyncCompress,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let jsonString = notification.object as? String else { return }
            Task { @MainActor [weak self] in
                self?.handleFinderHandoff(jsonString)
            }
        }
    }

    private func handleFinderHandoff(_ jsonString: String) {
        guard let payload = FinderExtensionHandoffPayload.decode(from: jsonString) else {
            return
        }
        DistributedNotificationCenter.default().postNotificationName(
            .litheFinderSyncAck,
            object: payload.id,
            userInfo: nil,
            deliverImmediately: true
        )
        guard handledFinderRequestIDs.insert(payload.id).inserted else {
            return
        }
        handledFinderRequestOrder.append(payload.id)
        if handledFinderRequestOrder.count > 128,
           let oldest = handledFinderRequestOrder.first {
            handledFinderRequestOrder.removeFirst()
            handledFinderRequestIDs.remove(oldest)
        }

        didReceiveFinderHandoff = true
        let urls = payload.paths.map { URL(fileURLWithPath: $0) }
        if let coordinator {
            coordinator.receive(urls: urls)
            settingsController?.close()
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    private func showSettings(tab: LitheSettingsTab? = nil) {
        if let settingsController {
            if let tab {
                settingsController.selectTab(tab, animated: true)
            }
            coordinator?.setSettingsWindowOpen(true)
            NSApp.activate(ignoringOtherApps: true)
            settingsController.window?.makeKeyAndOrderFront(nil)
            maybePromptForFinderExtension()
            return
        }
        let controller = LitheSettingsWindowController(initialTab: tab ?? .general) { [weak self] in
            guard let self else { return }
            self.settingsController = nil
            self.coordinator?.setSettingsWindowOpen(false)
            self.terminateIfIdle()
        }
        settingsController = controller
        coordinator?.setSettingsWindowOpen(true)
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
        maybePromptForFinderExtension()
    }

    private func terminateIfIdle() {
        if settingsController == nil,
           importantUpdateController?.isWindowVisible != true,
           !AppUpdateService.shared.hasActiveUpdateUI,
           coordinator?.hasActiveSession != true {
            NSApp.terminate(nil)
        }
    }

    private func maybePromptForFinderExtension() {
        guard !UserDefaults.standard.bool(forKey: LitheDefaults.finderExtensionPromptSeen),
              !isCheckingFinderExtensionPrompt,
              !isPresentingFinderExtensionPrompt,
              FinderExtensionManager.shared.hasBundledExtension() else {
            return
        }
        isCheckingFinderExtensionPrompt = true
        FinderExtensionState.shared.awaitStatus { [weak self] status in
            guard let self else { return }
            self.isCheckingFinderExtensionPrompt = false
            guard !UserDefaults.standard.bool(forKey: LitheDefaults.finderExtensionPromptSeen),
                  !self.isPresentingFinderExtensionPrompt else {
                return
            }
            if status == .enabled {
                UserDefaults.standard.set(true, forKey: LitheDefaults.finderExtensionPromptSeen)
                return
            }
            guard status == .disabled || status == .notRegistered,
                  let window = self.settingsController?.window,
                  window.isVisible else {
                return
            }
            self.presentFinderExtensionPrompt(on: window)
        }
    }

    private func presentFinderExtensionPrompt(on window: NSWindow) {
        isPresentingFinderExtensionPrompt = true
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.tr("finder.prompt.title", fallback: "在访达右键菜单中添加「用 Lithe 压缩」？")
        alert.informativeText = L10n.tr("finder.prompt.body", fallback: "开启后，在访达中选中支持的图片右键即可直接压缩。可在设置中关闭。")
        alert.addButton(withTitle: L10n.tr("common.enable", fallback: "开启"))
        alert.addButton(withTitle: L10n.tr("common.notNow", fallback: "暂不"))
        alert.beginSheetModal(for: window) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPresentingFinderExtensionPrompt = false
                UserDefaults.standard.set(true, forKey: LitheDefaults.finderExtensionPromptSeen)
                guard response == .alertFirstButtonReturn else { return }
                self.enableFinderExtensionFromPrompt(on: window)
            }
        }
    }

    private func enableFinderExtensionFromPrompt(on window: NSWindow) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = FinderExtensionManager.shared.enable()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self,
                          self.settingsController?.window === window,
                          window.isVisible else {
                        return
                    }
                    switch outcome {
                    case .enabled, .unavailable:
                        return
                    case let .needsManualEnablement(detail):
                        self.presentManualFinderExtensionAlert(
                            on: window,
                            message: L10n.tr("finder.prompt.manualTitle", fallback: "未能自动开启访达扩展"),
                            detail: detail.map {
                                L10n.fmt("finder.prompt.manualBodyWithDetail", fallback: "%@\n\n请在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动勾选 Lithe 访达扩展。", $0)
                            } ?? L10n.tr("finder.prompt.manualBody", fallback: "请在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动勾选 Lithe 访达扩展。")
                        )
                    case let .failed(message):
                        self.presentManualFinderExtensionAlert(
                            on: window,
                            message: L10n.tr("finder.prompt.failedTitle", fallback: "开启访达扩展失败"),
                            detail: L10n.fmt("finder.prompt.failedBody", fallback: "%@\n\n你也可以在「系统设置 → 通用 → 登录项与扩展 → 访达」中手动开启。", message)
                        )
                    }
                }
            }
        }
    }

    private func presentManualFinderExtensionAlert(
        on window: NSWindow,
        message: String,
        detail: String
    ) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: L10n.tr("finder.action.openSystemSettings", fallback: "打开系统设置"))
        alert.addButton(withTitle: L10n.tr("common.ok", fallback: "好"))
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                Task { @MainActor in
                    FinderExtensionManager.shared.openSystemSettings()
                }
            }
        }
    }
}
