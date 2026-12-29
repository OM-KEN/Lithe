import CryptoKit
import Darwin
import Foundation

@_silgen_name("flock")
private func litheFlock(_ fd: Int32, _ operation: Int32) -> Int32

enum FileLifecycleError: LocalizedError {
    case insufficientTemporarySpace(required: Int64, available: Int64)
    case sourceMissing(URL)
    case destinationChanged(URL)
    case invalidFile(URL)

    var errorDescription: String? {
        switch self {
        case let .insufficientTemporarySpace(required, available):
            L10n.fmt("error.file.insufficientSpace", fallback: "临时空间不足（需要 %lld 字节，可用 %lld 字节）", required, available)
        case let .sourceMissing(url):
            L10n.fmt("error.file.sourceMissing", fallback: "找不到原文件：%@", url.lastPathComponent)
        case let .destinationChanged(url):
            L10n.fmt("error.file.destinationChanged", fallback: "输出文件已被修改：%@", url.lastPathComponent)
        case let .invalidFile(url):
            L10n.fmt("error.file.invalidFile", fallback: "文件无效：%@", url.lastPathComponent)
        }
    }
}

enum OutputNaming {
    static func compressedURL(
        sourceURL: URL,
        format: LitheImageFormat,
        destinationDirectory: URL,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let base = "\(stem)-Lithed"
        var index = 1
        while true {
            let suffix = index == 1 ? "" : "-\(index)"
            let candidate = destinationDirectory
                .appendingPathComponent(base + suffix)
                .appendingPathExtension(format.fileExtension)
            if !fileExists(candidate) { return candidate }
            index += 1
        }
    }

    static func isCompressedOutputName(_ url: URL) -> Bool {
        let stem = url.deletingPathExtension().lastPathComponent
        let marker = "-Lithed"
        guard let range = stem.range(of: marker, options: .backwards),
              range.lowerBound > stem.startIndex else {
            return false
        }
        let trailing = stem[range.upperBound...]
        if trailing.isEmpty {
            return true
        }
        guard trailing.first == "-" else { return false }
        let numberPart = trailing.dropFirst()
        guard !numberPart.isEmpty,
              numberPart.allSatisfy(\.isASCII),
              let number = Int(numberPart),
              number >= 2 else {
            return false
        }
        return true
    }

    static func restoredURL(
        originalURL: URL,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        if !fileExists(originalURL) { return originalURL }
        let directory = originalURL.deletingLastPathComponent()
        let stem = originalURL.deletingPathExtension().lastPathComponent
        let ext = originalURL.pathExtension
        var index = 1
        while true {
            let suffix = index == 1 ? "-restored" : "-restored-\(index)"
            var candidate = directory.appendingPathComponent(stem + suffix)
            if !ext.isEmpty { candidate.appendPathExtension(ext) }
            if !fileExists(candidate) { return candidate }
            index += 1
        }
    }

    static func preservedURL(
        outputURL: URL,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let directory = outputURL.deletingLastPathComponent()
        let stem = outputURL.deletingPathExtension().lastPathComponent
        let ext = outputURL.pathExtension
        var index = 1
        while true {
            let suffix = index == 1 ? "-preserved" : "-preserved-\(index)"
            var candidate = directory.appendingPathComponent(stem + suffix)
            if !ext.isEmpty { candidate.appendPathExtension(ext) }
            if !fileExists(candidate) { return candidate }
            index += 1
        }
    }

    static func uniqueName(
        _ proposedName: String,
        usedNames: inout Set<String>
    ) -> String {
        if usedNames.insert(proposedName).inserted { return proposedName }
        let url = URL(fileURLWithPath: proposedName)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var index = 2
        while true {
            var name = "\(stem)-\(index)"
            if !ext.isEmpty { name += ".\(ext)" }
            if usedNames.insert(name).inserted { return name }
            index += 1
        }
    }
}

final class SessionFileStore: @unchecked Sendable {
    private struct TrackedNormalizedInput {
        let url: URL
        let itemID: UUID
        var byteCount: Int64
        var lastAccess: UInt64
    }

    static let defaultNormalizedInputBudgetBytes: Int64 = 512 * 1_024 * 1_024

    let rootURL: URL
    let normalizedInputBudgetBytes: Int64
    private let fileManager: FileManager
    private let manifestURL: URL
    private let lockFDGuard = NSLock()
    private var lockFD: Int32 = -1
    private let normalizedInputLock = NSLock()
    private var normalizedInputsByPath: [String: TrackedNormalizedInput] = [:]
    private var normalizedInputPinCounts: [UUID: Int] = [:]
    private var normalizedInputAccessClock: UInt64 = 0

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        useSessionLock: Bool = false,
        normalizedInputBudgetBytes: Int64 = SessionFileStore.defaultNormalizedInputBudgetBytes
    ) throws {
        self.fileManager = fileManager
        self.normalizedInputBudgetBytes = max(0, normalizedInputBudgetBytes)
        let base = baseDirectory ?? fileManager.temporaryDirectory
            .appendingPathComponent("com.lithe.app", isDirectory: true)
        try fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        rootURL = base.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: false)
        manifestURL = rootURL.appendingPathComponent(".lithe-session")
        if useSessionLock {
            let lockURL = rootURL.appendingPathComponent(".lithe-lock")
            let fd = Darwin.open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                try? fileManager.removeItem(at: rootURL)
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            guard litheFlock(fd, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                Darwin.close(fd)
                try? fileManager.removeItem(at: rootURL)
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EWOULDBLOCK)
            }
            lockFD = fd
        }
        do {
            try Data("Lithe session v1".utf8).write(to: manifestURL, options: .atomic)
        } catch {
            try? fileManager.removeItem(at: rootURL)
            releaseLock()
            throw error
        }
    }

    deinit {
        releaseLock()
    }

    static func cliBaseDirectory(fileManager: FileManager = .default) -> URL {
        fileManager.temporaryDirectory
            .appendingPathComponent("com.lithe.cli", isDirectory: true)
    }

    static func cleanAbandonedSessions(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        excludingSessionURL: URL? = nil,
        requireSessionLock: Bool = false,
        minimumAge: TimeInterval = 0,
        legacyLocklessMinimumAge: TimeInterval? = nil
    ) {
        let base = baseDirectory ?? fileManager.temporaryDirectory
            .appendingPathComponent("com.lithe.app", isDirectory: true)
        let excludedPath = excludingSessionURL?.standardizedFileURL.path
        guard let children = try? fileManager.contentsOfDirectory(
            at: base,
            includingPropertiesForKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey,
                .contentModificationDateKey,
            ],
            options: [.skipsHiddenFiles]
        ) else { return }
        let now = Date()
        for child in children where child.lastPathComponent.hasPrefix("session-") {
            if let excludedPath, child.standardizedFileURL.path == excludedPath {
                continue
            }
            let values = try? child.resourceValues(forKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey,
                .contentModificationDateKey,
            ])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else {
                continue
            }
            if minimumAge > 0 {
                guard let modified = values?.contentModificationDate,
                      now.timeIntervalSince(modified) >= minimumAge else {
                    continue
                }
            }
            let manifest = child.appendingPathComponent(".lithe-session")
            guard (try? Data(contentsOf: manifest)) == Data("Lithe session v1".utf8) else {
                continue
            }
            if requireSessionLock {
                let lockURL = child.appendingPathComponent(".lithe-lock")
                let fd = Darwin.open(lockURL.path, O_RDWR | O_NOFOLLOW)
                if fd < 0 {
                    if errno == ENOENT,
                       let legacyAge = legacyLocklessMinimumAge,
                       let modified = values?.contentModificationDate,
                       now.timeIntervalSince(modified) >= legacyAge {
                        let currentValues = try? child.resourceValues(forKeys: [.contentModificationDateKey])
                        if let refreshedModified = currentValues?.contentModificationDate,
                           now.timeIntervalSince(refreshedModified) >= legacyAge,
                           (try? Data(contentsOf: manifest)) == Data("Lithe session v1".utf8) {
                            try? fileManager.removeItem(at: child)
                        }
                    }
                    continue
                }
                guard litheFlock(fd, LOCK_EX | LOCK_NB) == 0 else {
                    Darwin.close(fd)
                    continue
                }
                defer {
                    _ = litheFlock(fd, LOCK_UN)
                    Darwin.close(fd)
                }
                guard (try? Data(contentsOf: manifest)) == Data("Lithe session v1".utf8) else {
                    continue
                }
                if minimumAge > 0 {
                    let currentValues = try? child.resourceValues(forKeys: [.contentModificationDateKey])
                    guard let modified = currentValues?.contentModificationDate,
                          now.timeIntervalSince(modified) >= minimumAge else {
                        continue
                    }
                }
                try? fileManager.removeItem(at: child)
            } else {
                try? fileManager.removeItem(at: child)
            }
        }
    }

    func ensureTemporaryCapacity(
        for sources: [URL],
        concurrencyWindow: Int? = nil,
        safetyMultiplier: Int64 = 3
    ) throws {
        let sizes = sources.map { url -> Int64 in
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        }
        let required: Int64
        if let window = concurrencyWindow, window > 0, window < sizes.count {
            required = sizes.sorted(by: >).prefix(window).reduce(Int64(0), +)
        } else {
            required = sizes.reduce(Int64(0), +)
        }
        let values = try rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let available = values.volumeAvailableCapacityForImportantUsage ?? Int64.max
        let safetyRequirement = max(required * max(1, safetyMultiplier), 32 * 1_024 * 1_024)
        guard available >= safetyRequirement else {
            throw FileLifecycleError.insufficientTemporarySpace(
                required: safetyRequirement,
                available: available
            )
        }
    }

    func removeItemDirectory(for id: UUID) {
        normalizedInputLock.lock()
        normalizedInputsByPath = normalizedInputsByPath.filter { $0.value.itemID != id }
        normalizedInputPinCounts.removeValue(forKey: id)
        normalizedInputLock.unlock()

        let url = rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try? fileManager.removeItem(at: url)
    }

    func pinNormalizedInput(itemID: UUID) {
        normalizedInputLock.lock()
        normalizedInputPinCounts[itemID, default: 0] += 1
        normalizedInputLock.unlock()
    }

    func unpinNormalizedInput(itemID: UUID) {
        let urlsToEvict: [URL]
        normalizedInputLock.lock()
        if let count = normalizedInputPinCounts[itemID] {
            if count <= 1 {
                normalizedInputPinCounts.removeValue(forKey: itemID)
            } else {
                normalizedInputPinCounts[itemID] = count - 1
            }
        }
        urlsToEvict = collectNormalizedInputsToEvictLocked()
        normalizedInputLock.unlock()
        for url in urlsToEvict {
            try? fileManager.removeItem(at: url)
        }
    }

    func recordNormalizedInput(at url: URL, itemID: UUID) {
        let byteCount = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            .map(Int64.init) ?? 0
        guard byteCount > 0 else { return }
        let path = url.standardizedFileURL.path
        let urlsToEvict: [URL]
        normalizedInputLock.lock()
        normalizedInputAccessClock &+= 1
        normalizedInputsByPath[path] = TrackedNormalizedInput(
            url: url.standardizedFileURL,
            itemID: itemID,
            byteCount: byteCount,
            lastAccess: normalizedInputAccessClock
        )
        urlsToEvict = collectNormalizedInputsToEvictLocked(excludingPath: path)
        normalizedInputLock.unlock()
        for evictURL in urlsToEvict {
            try? fileManager.removeItem(at: evictURL)
        }
    }

    private func collectNormalizedInputsToEvictLocked(excludingPath: String? = nil) -> [URL] {
        var totalBytes = normalizedInputsByPath.values.reduce(Int64(0)) { $0 + $1.byteCount }
        guard totalBytes > normalizedInputBudgetBytes else { return [] }
        let candidates = normalizedInputsByPath
            .filter {
                $0.key != excludingPath && (normalizedInputPinCounts[$0.value.itemID] ?? 0) == 0
            }
            .sorted { $0.value.lastAccess < $1.value.lastAccess }
        var evicted: [URL] = []
        for (path, entry) in candidates {
            guard totalBytes > normalizedInputBudgetBytes else { break }
            normalizedInputsByPath.removeValue(forKey: path)
            totalBytes -= entry.byteCount
            evicted.append(entry.url)
        }
        return evicted
    }

    func itemDirectory(for id: UUID) throws -> URL {
        let url = rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
        var isDirectory = ObjCBool(false)
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw FileLifecycleError.invalidFile(url) }
            return url
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            var createdDirectory = ObjCBool(false)
            guard fileManager.fileExists(atPath: url.path, isDirectory: &createdDirectory),
                  createdDirectory.boolValue else { throw error }
        }
        return url
    }

    func createSnapshot(sourceURL: URL, itemID: UUID) throws -> URL {
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw FileLifecycleError.sourceMissing(sourceURL)
        }
        let directory = try itemDirectory(for: itemID)
        let snapshot = directory.appendingPathComponent("source")
            .appendingPathExtension(sourceURL.pathExtension.lowercased())
        if clonefile(sourceURL.path, snapshot.path, 0) != 0 {
            try fileManager.copyItem(at: sourceURL, to: snapshot)
        }
        return snapshot
    }

    func candidateURL(
        itemID: UUID,
        format: LitheImageFormat,
        generation: Int,
        variant: String? = nil
    ) throws -> URL {
        let suffix = variant.map { "-\($0)" } ?? ""
        return try itemDirectory(for: itemID)
            .appendingPathComponent("candidate-\(generation)\(suffix)")
            .appendingPathExtension(format.fileExtension)
    }

    func normalizedInputURL(itemID: UUID) throws -> URL {
        try itemDirectory(for: itemID)
            .appendingPathComponent("normalized-input")
            .appendingPathExtension(LitheImageFormat.png.fileExtension)
    }

    func temporaryNormalizedInputURL(itemID: UUID) throws -> URL {
        try itemDirectory(for: itemID)
            .appendingPathComponent(".normalized-input-\(UUID().uuidString)")
            .appendingPathExtension(LitheImageFormat.png.fileExtension)
    }

    func normalizedPPMInputURL(itemID: UUID) throws -> URL {
        try itemDirectory(for: itemID)
            .appendingPathComponent("normalized-input")
            .appendingPathExtension("ppm")
    }

    func temporaryNormalizedPPMInputURL(itemID: UUID) throws -> URL {
        try itemDirectory(for: itemID)
            .appendingPathComponent(".normalized-input-\(UUID().uuidString)")
            .appendingPathExtension("ppm")
    }

    func hasAvailableTemporaryCapacity(bytes requiredBytes: Int64) -> Bool {
        let values = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let available = values?.volumeAvailableCapacityForImportantUsage ?? Int64.max
        return available >= requiredBytes
    }

    func publishInitial(
        candidateURL: URL,
        sourceURL: URL,
        format: LitheImageFormat,
        fixedDestinationDirectory: URL?
    ) throws -> (URL, PublishedFingerprint) {
        let destinationDirectory = fixedDestinationDirectory ?? sourceURL.deletingLastPathComponent()
        let finalURL = OutputNaming.compressedURL(
            sourceURL: sourceURL,
            format: format,
            destinationDirectory: destinationDirectory
        )
        try publishCopy(candidateURL: candidateURL, finalURL: finalURL)
        return (finalURL, try fingerprint(of: finalURL))
    }

    func republish(
        candidateURL: URL,
        sourceURL: URL,
        format: LitheImageFormat,
        currentPublishedURL: URL?,
        currentFingerprint: PublishedFingerprint?,
        fixedDestinationDirectory: URL?
    ) throws -> (URL, PublishedFingerprint, preservedOldOutput: Bool) {
        let oldIsUntouched = matchesPublishedFile(
            url: currentPublishedURL,
            fingerprint: currentFingerprint
        )

        let destinationDirectory = fixedDestinationDirectory ?? sourceURL.deletingLastPathComponent()
        if let currentPublishedURL,
           oldIsUntouched,
           currentPublishedURL.pathExtension.lowercased() == format.fileExtension {
            let temporary = currentPublishedURL.deletingLastPathComponent()
                .appendingPathComponent(".lithe-\(UUID().uuidString).tmp")
            let backupName = ".lithe-backup-\(UUID().uuidString)"
            let backupURL = currentPublishedURL.deletingLastPathComponent()
                .appendingPathComponent(backupName)
            try fileManager.copyItem(at: candidateURL, to: temporary)
            do {
                _ = try fileManager.replaceItemAt(
                    currentPublishedURL,
                    withItemAt: temporary,
                    backupItemName: backupName,
                    options: [.withoutDeletingBackupItem]
                )
            } catch {
                try? fileManager.removeItem(at: temporary)
                if fileManager.fileExists(atPath: backupURL.path),
                   !fileManager.fileExists(atPath: currentPublishedURL.path) {
                    try? fileManager.moveItem(at: backupURL, to: currentPublishedURL)
                }
                throw error
            }
            guard fileManager.fileExists(atPath: backupURL.path) else {
                throw FileLifecycleError.destinationChanged(currentPublishedURL)
            }
            let backupMatches = matchesPublishedFile(
                url: backupURL,
                fingerprint: currentFingerprint
            )
            if backupMatches {
                try? fileManager.removeItem(at: backupURL)
            } else {
                let preservedURL = OutputNaming.preservedURL(outputURL: currentPublishedURL)
                try? fileManager.moveItem(at: backupURL, to: preservedURL)
            }
            return (
                currentPublishedURL,
                try fingerprint(of: currentPublishedURL),
                !backupMatches
            )
        }

        let newURL = OutputNaming.compressedURL(
            sourceURL: sourceURL,
            format: format,
            destinationDirectory: destinationDirectory
        )
        try publishCopy(candidateURL: candidateURL, finalURL: newURL)

        var preservedOld = false
        if let currentPublishedURL,
           currentPublishedURL != newURL,
           fileManager.fileExists(atPath: currentPublishedURL.path) {
            if oldIsUntouched, let currentFingerprint {
                preservedOld = preserveOrRemovePublishedFile(
                    currentPublishedURL,
                    expectedFingerprint: currentFingerprint
                )
            } else {
                preservedOld = true
            }
        }
        return (newURL, try fingerprint(of: newURL), preservedOld)
    }

    func fingerprint(of url: URL) throws -> PublishedFingerprint {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              let modified = attributes[.modificationDate] as? Date else {
            throw FileLifecycleError.invalidFile(url)
        }
        let digest = try sha256Hex(of: url)
        return PublishedFingerprint(
            byteCount: size.int64Value,
            modificationTime: modified.timeIntervalSince1970,
            sha256: digest
        )
    }

    func sha256Hex(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func matchesPublishedFile(url: URL?, fingerprint expected: PublishedFingerprint?) -> Bool {
        guard let url,
              let expected,
              let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              let modified = attributes[.modificationDate] as? Date else {
            return false
        }
        guard size.int64Value == expected.byteCount,
              modified.timeIntervalSince1970 == expected.modificationTime else {
            return false
        }
        return (try? sha256Hex(of: url)) == expected.sha256
    }

    func contentsMatch(_ firstURL: URL, _ secondURL: URL) -> Bool {
        guard let firstAttributes = try? fileManager.attributesOfItem(atPath: firstURL.path),
              let secondAttributes = try? fileManager.attributesOfItem(atPath: secondURL.path),
              let firstSize = firstAttributes[.size] as? NSNumber,
              let secondSize = secondAttributes[.size] as? NSNumber,
              firstSize.int64Value == secondSize.int64Value,
              let firstHash = try? sha256Hex(of: firstURL),
              let secondHash = try? sha256Hex(of: secondURL) else {
            return false
        }
        return firstHash == secondHash
    }

    func contentsMatch(
        _ url: URL,
        expectedByteCount: Int64,
        expectedSHA256: String
    ) -> Bool {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value == expectedByteCount,
              let actualHash = try? sha256Hex(of: url) else {
            return false
        }
        return actualHash == expectedSHA256
    }

    func makeStagingDirectory() throws -> URL {
        let url = rootURL.appendingPathComponent("zip-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    func publishArtifact(sourceURL: URL, requestedURL: URL) throws -> URL {
        var finalURL = requestedURL
        var index = 2
        while fileManager.fileExists(atPath: finalURL.path) {
            let directory = requestedURL.deletingLastPathComponent()
            let stem = requestedURL.deletingPathExtension().lastPathComponent
            let ext = requestedURL.pathExtension
            finalURL = directory.appendingPathComponent("\(stem)-\(index)")
            if !ext.isEmpty { finalURL.appendPathExtension(ext) }
            index += 1
        }
        try publishCopy(candidateURL: sourceURL, finalURL: finalURL)
        return finalURL
    }

    func removePublishedArtifactIfUnmodified(
        _ url: URL,
        expectedFingerprint: PublishedFingerprint
    ) -> PublishedArtifactRemovalOutcome {
        guard fileManager.fileExists(atPath: url.path) else {
            return .alreadyMissing
        }
        let quarantined = url.deletingLastPathComponent()
            .appendingPathComponent(".lithe-undo-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: url, to: quarantined)
        } catch {
            return fileManager.fileExists(atPath: url.path) ? .failed : .alreadyMissing
        }
        if matchesPublishedFile(url: quarantined, fingerprint: expectedFingerprint) {
            do {
                try fileManager.removeItem(at: quarantined)
                return .removed
            } catch {
                try? fileManager.moveItem(at: quarantined, to: url)
                return .failed
            }
        }
        let destination = fileManager.fileExists(atPath: url.path)
            ? OutputNaming.preservedURL(outputURL: url)
            : url
        do {
            try fileManager.moveItem(at: quarantined, to: destination)
        } catch {
            return .failed
        }
        return .preservedChanged
    }

    func cleanup() {
        defer { releaseLock() }
        guard fileManager.fileExists(atPath: manifestURL.path) else { return }
        try? fileManager.removeItem(at: rootURL)
    }

    private func releaseLock() {
        lockFDGuard.lock()
        let fd = lockFD
        lockFD = -1
        lockFDGuard.unlock()
        guard fd >= 0 else { return }
        _ = litheFlock(fd, LOCK_UN)
        Darwin.close(fd)
    }

    private func publishCopy(candidateURL: URL, finalURL: URL) throws {
        try fileManager.createDirectory(
            at: finalURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let temporary = finalURL.deletingLastPathComponent()
            .appendingPathComponent(".lithe-\(UUID().uuidString).tmp")
        try fileManager.copyItem(at: candidateURL, to: temporary)
        do {
            try fileManager.moveItem(at: temporary, to: finalURL)
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    private func preserveOrRemovePublishedFile(
        _ url: URL,
        expectedFingerprint: PublishedFingerprint
    ) -> Bool {
        let quarantined = url.deletingLastPathComponent()
            .appendingPathComponent(".lithe-old-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: url, to: quarantined)
        } catch {
            return true
        }
        if matchesPublishedFile(url: quarantined, fingerprint: expectedFingerprint) {
            do {
                try fileManager.removeItem(at: quarantined)
                return false
            } catch {
                return true
            }
        }
        let destination = fileManager.fileExists(atPath: url.path)
            ? OutputNaming.preservedURL(outputURL: url)
            : url
        do {
            try fileManager.moveItem(at: quarantined, to: destination)
        } catch {
            return true
        }
        return true
    }
}
