import Foundation

enum L10n {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var overrideBundle: Bundle?
    }

    private static let state = State()

    static var activeBundle: Bundle {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.overrideBundle ?? .main
    }

    static var activeLocale: Locale {
        state.lock.lock()
        let bundle = state.overrideBundle
        state.lock.unlock()
        if let bundle, bundle.bundleURL.pathExtension == "lproj" {
            let identifier = bundle.bundleURL.deletingPathExtension().lastPathComponent
            if !identifier.isEmpty {
                return Locale(identifier: identifier)
            }
        }
        if let preferred = Bundle.main.preferredLocalizations.first {
            return Locale(identifier: preferred)
        }
        return .autoupdatingCurrent
    }

    static func withBundle<T>(_ bundle: Bundle?, perform body: () throws -> T) rethrows -> T {
        state.lock.lock()
        let previous = state.overrideBundle
        state.overrideBundle = bundle
        state.lock.unlock()
        defer {
            state.lock.lock()
            state.overrideBundle = previous
            state.lock.unlock()
        }
        return try body()
    }

    static func tr(_ key: String, fallback: String) -> String {
        activeBundle.localizedString(forKey: key, value: fallback, table: nil)
    }

    static func fmt(_ key: String, fallback: String, _ args: CVarArg...) -> String {
        String(format: tr(key, fallback: fallback), locale: activeLocale, arguments: args)
    }
}
