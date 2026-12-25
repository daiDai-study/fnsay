import Foundation

enum TextTransforms {
    private static func hasHan(_ s: String) -> Bool { s.range(of: #"\p{Han}"#, options: .regularExpression) != nil }
    private static func hasLatin(_ s: String) -> Bool { s.range(of: #"\p{Latin}"#, options: .regularExpression) != nil }

    static func isEnglish(_ text: String) -> Bool { hasLatin(text) && !hasHan(text) }

    static func needsTranslation(_ text: String, mode: OutputMode) -> Bool {
        switch mode {
        case .toEnglish: return hasHan(text)
        case .toChinese: return hasLatin(text)
        default: return false
        }
    }

    static func validTranslation(source: String, result: String, mode: OutputMode) -> Bool {
        guard result != source else { return false }
        switch mode {
        case .toEnglish: return isEnglish(result)
        case .toChinese: return hasHan(result)
        default: return false
        }
    }

    // Catch unintended English ↔ Chinese translation before automatic paste.
    // A mixed transcript should keep both scripts. Digits alone are ambiguous.
    static func changedLanguage(source: String, result: String) -> Bool {
        let han = hasHan(source), latin = hasLatin(source)
        if han && latin { return !hasHan(result) || !hasLatin(result) }
        guard han || latin else { return false }
        return latin ? hasHan(result) : (!hasHan(result) && hasLatin(result))
    }

    // Remove only standalone fillers with punctuation, never phrases like “那个就是”.
    static func lightCleanup(_ text: String) -> String {
        let value = text.replacingOccurrences(
            of: #"(?m)(^|[，。！？、；,!?;]\h*)(?:[嗯呃]+[，、,]\h*)+"#,
            with: "$1", options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? text : value
    }

    static func apply(_ text: String, mode: AppModel.Mode) -> String {
        let cleaned = clean(text)
        guard !cleaned.isEmpty else { return "" }

        switch mode {
        case .clean:
            return endSentence(cleaned)
        case .concise:
            let value = cleaned.replacingOccurrences(
                of: "我觉得|我认为|其实|基本上|大概|可能会|然后",
                with: "",
                options: .regularExpression
            )
            return endSentence(value)
        case .formal:
            let replacements = [
                "我想说的是": "现说明",
                "我想说": "现说明",
                "你们": "贵方",
                "我们": "我方",
                "挺": "较为"
            ]
            let value = replacements.reduce(cleaned) { result, item in
                result.replacingOccurrences(of: item.key, with: item.value)
            }
            return endSentence(value)
        case .bullets:
            return cleaned
                .components(separatedBy: CharacterSet(charactersIn: "。！？!?\n"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { "• \($0)" }
                .joined(separator: "\n")
        }
    }

    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(
                of: "嗯+|呃+|啊+|那个|就是|然后呢|\\s+",
                with: " ",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func endSentence(_ text: String) -> String {
        guard let last = text.last, !"。！？.!?".contains(last) else { return text }
        return text + "。"
    }
}
