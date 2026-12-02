import CarryCore
import Foundation

/// Builds docs/localization-support.csv: every language each engine supports, with a rough
/// expected-accuracy rating.
///
/// Whisper ratings follow the word error rates OpenAI published for its large models on the
/// FLEURS speech benchmark (Whisper paper, Radford et al. 2022, and the large-v3 model card):
/// high ≈ under 10% WER, medium ≈ 10–25%, low ≈ over 25%. Apple publishes no error rates, so its
/// ratings are an estimate from how widely the language is used, plus our own test on sung
/// English. Singing is harder than speech for every engine, and smaller Whisper models score lower.
enum LanguageReport {
    static let whisperHigh: Set<String> = [
        "en", "es", "it", "pt", "de", "ja", "ru", "pl", "fr", "ko", "ca", "nl", "tr", "sv", "id", "uk",
        "zh", "ms", "fi",
    ]
    static let whisperMedium: Set<String> = [
        "vi", "no", "cs", "ro", "el", "da", "hu", "he", "ar", "sk", "hr", "sr", "bg", "gl", "th", "hi",
        "bs", "mk", "sl", "lt", "lv", "et", "af", "ta", "ur", "tl", "be", "kk", "cy", "is", "fa", "az",
        "mr", "sw", "ur", "nn", "yue",
    ]
    static let appleTested: Set<String> = ["en-US"]
    static let appleMediumLanguages: Set<String> = ["mul", "ks", "mai", "or", "ne"]

    static func csv(date: Date) async -> String {
        let day = date.formatted(.iso8601.year().month().day())
        var rows = ["engine,language,code,english_name,model_download,expected_accuracy,google_translate,google_code,meta_omnilingual_asr,meta_mms_asr,notes,as_of"]
        for l in await LanguageOption.available() {
            let lang = Locale(identifier: l.code).language.languageCode?.identifier ?? l.code
            let quality: String, note: String
            if appleTested.contains(l.code) {
                (quality, note) = ("high", "tested on sung vocals: 98% of lyric words lined up")
            } else if appleMediumLanguages.contains(lang) {
                (quality, note) = ("medium", "estimate; not tested")
            } else {
                (quality, note) = ("high", "estimate; not tested")
            }
            rows.append(row("Apple", l, english(lang), "by macOS on first use (if not already installed)", quality, note, day))
        }
        for l in WhisperEngine.languages {
            let quality = whisperHigh.contains(l.code) ? "high" : whisperMedium.contains(l.code) ? "medium" : "low"
            var note = "from published Whisper WER (large models)"
            if l.code == "en" { note = "tested on sung vocals with Small: 99% of lyric words lined up" }
            rows.append(row("WhisperKit", l, english(l.code), "one model for all languages, on first use", quality, note, day))
        }
        // Languages Google Translate offers that neither engine can transcribe. Script variants of
        // a language already listed (e.g. Punjabi in Shahmukhi) show in that language's google_code.
        let covered = Set((await LanguageOption.available()).map(\.code).map(base) + WhisperEngine.languages.map(\.code).map(base))
        for g in GoogleTranslate.languages where !covered.contains(base(g.code)) && !covered.contains(googleToEngine(g.code)) {
            rows.append([
                "none", "\(g.name) (\(g.code))", g.code, g.name, "", "no transcription",
                "yes", g.code, meta(MetaASR.covered[g.code]?.omnilingual), meta(MetaASR.covered[g.code]?.mms),
                "Google Translate only (reference); no on-device engine transcribes it yet",
                GoogleTranslate.asOf,
            ].map(field).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    /// The language part of a code: "pt-BR" → "pt", "yue-CN" → "yue".
    static func base(_ code: String) -> String { String(code.split(separator: "-").first ?? Substring(code)) }

    /// Google's older codes for the same languages.
    static let engineToGoogle = ["he": "iw", "jv": "jw", "fil": "tl", "nb": "no"]
    static func googleToEngine(_ code: String) -> String {
        let b = base(code)
        return engineToGoogle.first { $0.value == b }?.key ?? b
    }

    /// Google Translate codes covering an engine language code, e.g. "pa-IN" → "pa, pa-Arab";
    /// empty when Google doesn't offer it.
    static func googleCodes(_ code: String) -> [String] {
        let b = base(code)
        let g = engineToGoogle[b] ?? b
        if b == "zh" {
            if code == "zh-TW" || code == "zh-HK" { return ["zh-TW"] }
            if code == "zh-CN" { return ["zh-CN"] }
            return ["zh-CN", "zh-TW"]
        }
        if code == "pt-PT" { return ["pt-PT"] }
        if code == "pt-BR" { return ["pt"] }
        if code == "fr-CA" { return ["fr-CA"] }
        return GoogleTranslate.languages.map(\.code).filter { base($0) == g && !($0 == "pt-PT" || $0 == "fr-CA") }
    }

    /// "yes (ids)" or "no", for the Meta reference columns.
    static func meta(_ ids: String?) -> String {
        guard let ids, !ids.isEmpty else { return "no" }
        return "yes (\(ids))"
    }

    static func english(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    static func row(_ engine: String, _ l: LanguageOption, _ english: String, _ model: String, _ q: String, _ note: String, _ day: String) -> String {
        let google = googleCodes(l.code)
        return [engine, l.label, l.code, english, model, q, google.isEmpty ? "no" : "yes", google.joined(separator: " "), "", "", note, day]
            .map(field).joined(separator: ",")
    }

    static func field(_ s: String) -> String {
        s.contains(",") || s.contains("\"") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
