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

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        LitheDefaults.register()
        CompressionMetalResources.warmUpInBackground()
        DispatchQueue.global(qos: .utility).async {
            SessionFileStore.cleanAbandonedSessions()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let coordinator = try SessionCoordinator(onOpenSettings: { [weak self] in
                self?.showSettings()
            })
            self.coordinator = coordinator
            if !pendingURLs.isEmpty {
                coordinator.receive(urls: pendingURLs)
                pendingURLs.removeAll()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                    guard let self, self.coordinator?.hasActiveSession != true else { return }
                    self.showSettings()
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
        coordinator?.prepareForTermination()
        return .terminateNow
    }

    private func showSettings() {
        if let settingsController {
            coordinator?.setSettingsWindowOpen(true)
            NSApp.activate(ignoringOtherApps: true)
            settingsController.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = LitheSettingsWindowController { [weak self] in
            guard let self else { return }
            self.settingsController = nil
            self.coordinator?.setSettingsWindowOpen(false)
            if self.coordinator?.hasActiveSession != true {
                NSApp.terminate(nil)
            }
        }
        settingsController = controller
        coordinator?.setSettingsWindowOpen(true)
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
    }
}

@MainActor
private final class LitheSettingsWindowController: NSWindowController, NSWindowDelegate {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        let hostingView = NSHostingView(rootView: LitheSettingsView())
        hostingView.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        let fitting = hostingView.fittingSize
        let contentSize = NSSize(
            width: max(460, fitting.width),
            height: max(260, fitting.height)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Lithe 设置"
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        super.init(window: window)
        window.delegate = self
        window.setContentSize(contentSize)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) { onClose() }
}
