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
        var rows = ["engine,language,code,english_name,model_download,expected_accuracy,notes,as_of"]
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
        return rows.joined(separator: "\n") + "\n"
    }

    static func english(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    static func row(_ engine: String, _ l: LanguageOption, _ english: String, _ model: String, _ q: String, _ note: String, _ day: String) -> String {
        [engine, l.label, l.code, english, model, q, note, day].map(field).joined(separator: ",")
    }

    static func field(_ s: String) -> String {
        s.contains(",") || s.contains("\"") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
