import Foundation
import Speech

/// A language the on-device recognizer can use, labelled for a picker.
public struct LanguageOption: Identifiable, Hashable, Sendable {
    /// BCP 47 tag, e.g. `fr-FR`.
    public let code: String
    /// e.g. `English (en-US)` or `Français (French, fr-FR)`.
    public let label: String
    /// True when the speech model is already on this Mac; otherwise it downloads on first use.
    public let isInstalled: Bool
    public var id: String { code }

    public init(code: String, isInstalled: Bool = false) {
        self.code = code
        self.label = Self.label(for: code)
        self.isInstalled = isInstalled
    }

    public init(code: String, label: String, isInstalled: Bool = false) {
        self.code = code
        self.label = label
        self.isInstalled = isInstalled
    }

    /// The language's own name, then its English name when that differs, then the tag:
    /// `English (en-US)`, `Français (French, fr-FR)`, `日本語 (Japanese, ja-JP)`.
    public static func label(for code: String) -> String {
        let locale = Locale(identifier: code)
        guard let lang = locale.language.languageCode?.identifier else { return code }
        let english = Locale(identifier: "en").localizedString(forLanguageCode: lang)
        let native = locale.localizedString(forLanguageCode: lang).map { capitalizeFirst($0, locale) }
        switch (native, english) {
        case let (n?, e?) where n.caseInsensitiveCompare(e) != .orderedSame: return "\(n) (\(e), \(code))"
        case let (n?, _): return "\(n) (\(code))"
        case let (nil, e?): return "\(e) (\(code))"
        default: return code
        }
    }

    private static func capitalizeFirst(_ s: String, _ locale: Locale) -> String {
        guard let first = s.first else { return s }
        return String(first).uppercased(with: locale) + s.dropFirst()
    }

    /// Every language Apple's on-device transcriber supports here, installed or downloadable,
    /// sorted by label.
    public static func available() async -> [LanguageOption] {
        let installed = Set(await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        let supported = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        return Set(supported).union(installed)
            .map { LanguageOption(code: $0, isInstalled: installed.contains($0)) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }
}
