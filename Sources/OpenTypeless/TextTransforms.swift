import Foundation

enum TextTransforms {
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
