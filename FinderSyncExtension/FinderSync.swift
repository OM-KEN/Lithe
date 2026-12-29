import AppKit
import FinderSync
import Foundation

private struct FinderHandoffPayload: Codable {
    let id: String
    let paths: [String]
}

@objc(LitheFinderSync)
final class LitheFinderSync: FIFinderSync {
    private static let hostBundleIdentifier = "com.lithe.app"
    private static let supportedExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "tif", "tiff", "bmp"]
    private static let compressNotification = Notification.Name("com.lithe.app.finderSyncCompress")
    private static let readyNotification = Notification.Name("com.lithe.app.finderSyncReady")
    private static let ackNotification = Notification.Name("com.lithe.app.finderSyncAck")

    private var mountObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var pendingPayloads: [String: String] = [:]

    override init() {
        super.init()
        updateMonitoredDirectories()

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let mountObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateMonitoredDirectories()
        }
        let unmountObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateMonitoredDirectories()
        }
        mountObservers = [mountObserver, unmountObserver]

        let distributedCenter = DistributedNotificationCenter.default()
        let readyObserver = distributedCenter.addObserver(
            forName: Self.readyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.flushPendingPayloads()
        }
        let ackObserver = distributedCenter.addObserver(
            forName: Self.ackNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let requestID = notification.object as? String else { return }
            self?.pendingPayloads.removeValue(forKey: requestID)
        }
        distributedObservers = [readyObserver, ackObserver]
    }

    deinit {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in mountObservers {
            workspaceCenter.removeObserver(observer)
        }
        let distributedCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distributedCenter.removeObserver(observer)
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems else {
            return nil
        }
        let selectedURLs = Self.supportedImageURLs(
            from: FIFinderSyncController.default().selectedItemURLs() ?? []
        )
        guard !selectedURLs.isEmpty else {
            return nil
        }

        let menu = NSMenu(title: "")
        let menuTitle = Self.localizedMenuTitle()
        let item = NSMenuItem(
            title: menuTitle,
            action: #selector(compressSelectedImages(_:)),
            keyEquivalent: ""
        )
        item.target = self
        if let icon = Self.menuIcon() {
            item.image = icon
        }
        menu.addItem(item)
        return menu
    }

    @objc private func compressSelectedImages(_ sender: AnyObject?) {
        let selectedURLs = Self.supportedImageURLs(
            from: FIFinderSyncController.default().selectedItemURLs() ?? []
        )
        guard !selectedURLs.isEmpty,
              let hostAppURL = Self.resolveHostAppURL() else {
            return
        }

        let requestID = UUID().uuidString
        let payload = FinderHandoffPayload(
            id: requestID,
            paths: selectedURLs.map(\.path)
        )
        guard let data = try? JSONEncoder().encode(payload),
              let jsonString = String(data: data, encoding: .utf8) else {
            return
        }

        pendingPayloads[requestID] = jsonString
        schedulePendingPayloadExpiry(requestID: requestID)

        if let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.hostBundleIdentifier
        ).first, !running.isTerminated {
            postPayload(jsonString)
            // If the host app was in the middle of quitting and never acks, launch it cleanly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.pendingPayloads[requestID] != nil else { return }
                self.launchHostApp(at: hostAppURL)
            }
        } else {
            launchHostApp(at: hostAppURL)
        }
    }

    private func launchHostApp(at hostAppURL: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(
            at: hostAppURL,
            configuration: configuration
        ) { [weak self] _, error in
            if let error {
                NSLog("LitheFinderSync: failed to launch Lithe: %@", error.localizedDescription)
                return
            }
            DispatchQueue.main.async {
                self?.flushPendingPayloads()
            }
        }
    }

    private func flushPendingPayloads() {
        for jsonString in pendingPayloads.values {
            postPayload(jsonString)
        }
    }

    private func postPayload(_ jsonString: String) {
        DistributedNotificationCenter.default().postNotificationName(
            Self.compressNotification,
            object: jsonString,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func schedulePendingPayloadExpiry(requestID: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.pendingPayloads.removeValue(forKey: requestID)
        }
    }

    private func updateMonitoredDirectories() {
        var directories: Set<URL> = [URL(fileURLWithPath: "/", isDirectory: true)]
        if let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: [.skipHiddenVolumes]
        ) {
            for volume in volumes {
                directories.insert(volume.standardizedFileURL)
            }
        }
        FIFinderSyncController.default().directoryURLs = directories
    }

    private static func supportedImageURLs(from urls: [URL]) -> [URL] {
        var seen: Set<URL> = []
        return urls.compactMap { url in
            guard url.isFileURL,
                  !url.hasDirectoryPath,
                  supportedExtensions.contains(url.pathExtension.lowercased()) else {
                return nil
            }
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized).inserted else {
                return nil
            }
            return standardized
        }
    }

    private static func resolveHostAppURL() -> URL? {
        // Extension bundle lives at <Host>.app/Contents/PlugIns/LitheFinderSync.appex.
        // Avoid calling Bundle(url:) on the parent app inside App Sandbox because reading
        // the outer Info.plist can fail and accidentally fall back to /Applications/Lithe.app.
        let plugInsURL = Bundle.main.bundleURL.deletingLastPathComponent()
        let contentsURL = plugInsURL.deletingLastPathComponent()
        let candidate = contentsURL.deletingLastPathComponent().standardizedFileURL
        if plugInsURL.lastPathComponent == "PlugIns",
           contentsURL.lastPathComponent == "Contents",
           candidate.pathExtension == "app" {
            return candidate
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: hostBundleIdentifier)
    }

    private static let menuIconLock = NSLock()
    private static var cachedLightMenuIcon: NSImage?
    private static var cachedDarkMenuIcon: NSImage?
    private static var cachedFallbackMenuIcon: NSImage?

    private static func menuIcon() -> NSImage? {
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?
            .caseInsensitiveCompare("Dark") == .orderedSame

        menuIconLock.lock()
        if let cached = isDark ? cachedDarkMenuIcon : cachedLightMenuIcon {
            menuIconLock.unlock()
            return cached
        }
        menuIconLock.unlock()

        let targetSize = NSSize(width: 16, height: 16)
        if let iconURL = Bundle.main.url(forResource: "LitheMenuIcon", withExtension: "pdf"),
           let pdfImage = NSImage(contentsOf: iconURL) {
            // FinderSync serializes NSMenuItem images across XPC, where PDF template
            // flags can be dropped in Dark Mode. Provide crisp 1x/2x appearance-tinted
            // bitmaps while still marking isTemplate = true for highlight inversion.
            let tintColor = isDark
                ? NSColor(calibratedWhite: 0.90, alpha: 1.0)
                : NSColor(calibratedWhite: 0.14, alpha: 1.0)
            let image = NSImage(size: targetSize)
            for pixelSize in [16, 32] {
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil,
                    pixelsWide: pixelSize,
                    pixelsHigh: pixelSize,
                    bitsPerSample: 8,
                    samplesPerPixel: 4,
                    hasAlpha: true,
                    isPlanar: false,
                    colorSpaceName: .calibratedRGB,
                    bytesPerRow: 0,
                    bitsPerPixel: 0
                ) else { continue }
                rep.size = targetSize
                NSGraphicsContext.saveGraphicsState()
                if let context = NSGraphicsContext(bitmapImageRep: rep) {
                    NSGraphicsContext.current = context
                    context.imageInterpolation = .high
                    let rect = NSRect(origin: .zero, size: targetSize)
                    pdfImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    tintColor.setFill()
                    rect.fill(using: .sourceIn)
                }
                NSGraphicsContext.restoreGraphicsState()
                image.addRepresentation(rep)
            }
            if !image.representations.isEmpty {
                image.isTemplate = true
                image.accessibilityDescription = localizedMenuTitle()
                menuIconLock.lock()
                if isDark {
                    cachedDarkMenuIcon = image
                } else {
                    cachedLightMenuIcon = image
                }
                menuIconLock.unlock()
                return image
            }
        }
        menuIconLock.lock()
        if let cachedFallback = cachedFallbackMenuIcon {
            menuIconLock.unlock()
            return cachedFallback
        }
        menuIconLock.unlock()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard let image = NSImage(
            systemSymbolName: "arrow.down.right.and.arrow.up.left",
            accessibilityDescription: localizedMenuTitle()
        )?.withSymbolConfiguration(config) else {
            return nil
        }
        image.isTemplate = true
        menuIconLock.lock()
        cachedFallbackMenuIcon = image
        menuIconLock.unlock()
        return image
    }

    private static func localizedMenuTitle() -> String {
        Bundle(for: LitheFinderSync.self).localizedString(
            forKey: "finder.menu.compress",
            value: "用 Lithe 压缩",
            table: nil
        )
    }
}
