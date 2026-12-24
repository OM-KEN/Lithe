import Foundation

struct SemanticVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init?(tag: String) {
        let value = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0,
              let patch = Int(parts[2]), patch >= 0,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct AppRelease: Equatable, Sendable {
    static let importantUpdateMarker = "<!-- lithe:important-update -->"

    let version: SemanticVersion
    let pageURL: URL
    let isImportantUpdate: Bool
    let releaseNotes: String

    init(
        version: SemanticVersion,
        pageURL: URL,
        isImportantUpdate: Bool = false,
        releaseNotes: String = ""
    ) {
        self.version = version
        self.pageURL = pageURL
        self.isImportantUpdate = isImportantUpdate
        self.releaseNotes = releaseNotes
    }

    var hasTrustedPageURL: Bool {
        pageURL.scheme?.lowercased() == "https"
            && pageURL.host?.lowercased() == "github.com"
    }

    func displayNotes(localization: String?) -> String {
        let text = releaseNotes
            .replacingOccurrences(of: Self.importantUpdateMarker, with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let englishHeadings = ["## What's New", "## Fixes"]
        let chineseHeadings = ["## 新功能", "## 修复"]
        let prefersEnglish = localization?.lowercased().hasPrefix("en") == true
        let preferredHeadings = prefersEnglish ? englishHeadings : chineseHeadings
        let fallbackHeadings = prefersEnglish ? chineseHeadings : englishHeadings
        var preamble = ""
        var sections: [(heading: String, content: String)] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") {
                sections.append((line.trimmingCharacters(in: .whitespaces), ""))
            } else if sections.isEmpty {
                preamble += line + "\n"
            } else {
                sections[sections.count - 1].content += line + "\n"
            }
        }
        let populatedSections = sections.filter {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let preferred = populatedSections.filter { preferredHeadings.contains($0.heading) }
        let selected = preferred.isEmpty
            ? populatedSections.filter { fallbackHeadings.contains($0.heading) }
            : preferred
        if !selected.isEmpty {
            return selected.map {
                $0.heading + "\n" + $0.content.trimmingCharacters(in: .whitespacesAndNewlines)
            }.joined(separator: "\n\n")
        }
        return populatedSections.isEmpty
            && preamble.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : text
    }
}

enum LatestReleaseParseResult: Equatable, Sendable {
    case release(AppRelease)
    case noStableRelease
    case failure
}

enum LatestReleaseParser {
    private struct Response: Decodable {
        let tagName: String
        let htmlURL: URL
        let body: String?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
        }
    }

    static func parse(statusCode: Int, data: Data) -> LatestReleaseParseResult {
        if statusCode == 404 { return .noStableRelease }
        guard (200 ..< 300).contains(statusCode),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              let version = SemanticVersion(tag: response.tagName),
              response.htmlURL.scheme?.lowercased() == "https" else { return .failure }
        let isImportant = response.body?
            .components(separatedBy: .newlines)
            .contains(AppRelease.importantUpdateMarker) == true
        let release = AppRelease(
            version: version,
            pageURL: response.htmlURL,
            isImportantUpdate: isImportant,
            releaseNotes: response.body ?? ""
        )
        guard release.hasTrustedPageURL else { return .failure }
        return .release(release)
    }
}

enum AppUpdateCheckOutcome: Equatable, Sendable {
    case success
    case noStableRelease
    case failure
}

struct AppUpdateSchedule: Equatable, Sendable {
    static let failureRetryInterval: TimeInterval = 60 * 60

    var lastSuccessfulCheck: Date?
    var lastFailedCheck: Date?

    func shouldRunAutomaticCheck(
        at now: Date,
        enabled: Bool,
        calendar: Calendar = .current
    ) -> Bool {
        guard enabled else { return false }
        if let lastSuccessfulCheck,
           calendar.isDate(lastSuccessfulCheck, inSameDayAs: now) {
            return false
        }
        if let lastFailedCheck {
            let elapsed = now.timeIntervalSince(lastFailedCheck)
            if elapsed >= 0, elapsed < Self.failureRetryInterval {
                return false
            }
        }
        return true
    }

    mutating func record(_ outcome: AppUpdateCheckOutcome, at date: Date) {
        switch outcome {
        case .success, .noStableRelease:
            lastSuccessfulCheck = date
            lastFailedCheck = nil
        case .failure:
            lastFailedCheck = date
        }
    }
}
