import Foundation

enum ASRProviderKind: String, CaseIterable, Identifiable {
    case localQwen
    case openAICompatible

    var id: String { rawValue }
    var name: String {
        switch self {
        case .localQwen: return "本地 Qwen"
        case .openAICompatible: return "外部 API"
        }
    }
}

enum TextProcessorKind: String, CaseIterable, Identifiable {
    case localSpark
    case openAICompatible

    var id: String { rawValue }
    var name: String {
        switch self {
        case .localSpark: return "本地 Spark"
        case .openAICompatible: return "外部 API"
        }
    }
}

enum LocalTextModel: String, CaseIterable, Identifiable {
    case sparkX25

    var id: String { rawValue }
    var name: String { "Spark-X2.5-1.7B" }
    var descriptor: LocalModelDescriptor { .spark }
}

enum SettingsKeys {
    static let asrProvider = "asrProvider"
    static let asrBackend = "asrBackend"
    static let asrBaseURL = "asrBaseURL"
    static let asrModel = "asrRemoteModel"
    static let textProcessingEnabled = "textProcessingEnabled"
    static let textProcessor = "textProcessor"
    static let llmBaseURL = "llmBaseURL"
    static let llmModel = "llmRemoteModel"
    static let textProcessingPrompt = "textProcessingPrompt"
    static let modelDownloadSource = "modelDownloadSource"
    static let localTextModel = "localTextModel"
}

enum PromptDefaults {
    static let textProcessing = "请将下面的口述转写整理成清晰、自然、可以直接使用的中文。\n只修正明显的口头禅、无意义重复和识别错误；不要擅自改变语气、态度、措辞强度或信息内容。\n如果重复可能是在强调、犹豫或表达语气，请保留。\n只输出整理后的正文，不要解释过程，不要加引号。"
}

extension QwenASRBackend {
    var modelDescriptor: LocalModelDescriptor {
        switch self {
        case .mlx4bit: return .qwenMLX4Bit
        case .mlx8bit: return .qwenMLX8Bit
        case .mlx06B4bit: return .qwen06BMLX4Bit
        case .mlx06B8bit: return .qwen06BMLX8Bit
        }
    }
}
