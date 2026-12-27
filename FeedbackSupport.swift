import Foundation

struct FeedbackEnvironment: Equatable, Sendable {
    let appVersion: String
    let macOSVersion: String
    let architecture: String

    static func current(appVersion: String) -> FeedbackEnvironment {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return FeedbackEnvironment(
            appVersion: appVersion,
            macOSVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            architecture: currentArchitecture
        )
    }

    private static var currentArchitecture: String {
        #if arch(arm64)
        "Apple Silicon"
        #elseif arch(x86_64)
        "Intel"
        #else
        "Unknown"
        #endif
    }
}

enum FeedbackSupport {
    static let recipient = "omken.feedback@gmail.com"
    static let githubIssueChooserURL = URL(
        string: "https://github.com/OM-KEN/Lithe/issues/new/choose"
    )!

    static func emailURL(for environment: FeedbackEnvironment) -> URL? {
        let subject = L10n.fmt("feedback.email.subject", fallback: "[Lithe][问题反馈] v%@", environment.appVersion)
        let body = L10n.fmt(
            "feedback.email.body",
            fallback: """
            请在下方描述问题或建议：

            【问题描述】


            【复现步骤（如适用）】
            1.
            2.

            【预期结果】


            【补充信息】


            ---
            以下信息由 Lithe 自动生成：
            Lithe 版本：%@
            macOS 版本：%@
            芯片架构：%@
            不包含图片内容、文件路径、设置或日志。
            """,
            environment.appVersion,
            environment.macOSVersion,
            environment.architecture
        )

        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }
}
