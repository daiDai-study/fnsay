import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum OnboardingStep {
        case introduction
        case recording
        case processing
        case complete
    }

    enum Mode: String, CaseIterable, Identifiable {
        case clean = "自然整理"
        case concise = "简洁一点"
        case formal = "正式语气"
        case bullets = "变成要点"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .clean: return "sparkles"
            case .concise: return "arrow.down.right"
            case .formal: return "textformat"
            case .bullets: return "list.bullet"
            }
        }
    }

    struct Language: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static let languages = [
        Language(id: "zh-CN", name: "普通话"),
        Language(id: "en-US", name: "English")
    ]

    @Published var transcript = ""
    @Published var output = ""
    @Published var isRecording = false
    @Published var isReviewing = false
    @Published var isShaping = false
    @Published var status = "准备就绪"
    @Published var selectedLanguage = languages[0]
    @Published var selectedASRBackend: QwenASRBackend
    @Published var selectedASRProvider: ASRProviderKind
    @Published var textProcessingEnabled: Bool
    @Published var selectedTextProcessor: TextProcessorKind
    @Published var selectedLocalTextModel: LocalTextModel
    @Published var remoteASRBaseURL: String
    @Published var remoteASRModel: String
    @Published var remoteASRAPIKey: String
    @Published var remoteLLMBaseURL: String
    @Published var remoteLLMModel: String
    @Published var remoteLLMAPIKey: String
    @Published var textProcessingPrompt: String
    @Published var selectedMode: Mode = .clean
    @Published var engineLabel = "Qwen3-ASR 1.7B · 本地"
    @Published var isOnboarding: Bool
    @Published var onboardingStep: OnboardingStep = .introduction

    static let onboardingPhrase = "你好，Open Typeless，请帮我把这段话整理成清晰的文字。"

    private var speech: SpeechRecognitionServicing
    private var spark: SparkModelClient?
    private let hotKey = GlobalHotKey()
    private var insertionTarget: TextInjector.Target?
    private var recorderPanel: RecorderPanelController?
    private var didReceiveFinalTranscript = false

    init(speech: SpeechRecognitionServicing? = nil) {
        let defaults = UserDefaults.standard
        let configuredBackend = QwenASRBackend(
            rawValue: defaults.string(forKey: SettingsKeys.asrBackend) ?? "mlx8bit"
        ) ?? .mlx8bit
        let configuredASRProvider = ASRProviderKind(
            rawValue: defaults.string(forKey: SettingsKeys.asrProvider) ?? ASRProviderKind.localQwen.rawValue
        ) ?? .localQwen
        let configuredProcessor = TextProcessorKind(
            rawValue: defaults.string(forKey: SettingsKeys.textProcessor) ?? TextProcessorKind.localSpark.rawValue
        ) ?? .localSpark
        let configuredLocalTextModel = LocalTextModel(
            rawValue: defaults.string(forKey: SettingsKeys.localTextModel) ?? LocalTextModel.sparkX25.rawValue
        ) ?? .sparkX25
        let processingEnabled = defaults.object(forKey: SettingsKeys.textProcessingEnabled) == nil
            ? false
            : defaults.bool(forKey: SettingsKeys.textProcessingEnabled)
        let configuredASRBaseURL = defaults.string(forKey: SettingsKeys.asrBaseURL) ?? "https://api.openai.com/v1"
        let configuredASRModel = defaults.string(forKey: SettingsKeys.asrModel) ?? "whisper-1"
        let configuredASRAPIKey = ""
        let configuredLLMBaseURL = defaults.string(forKey: SettingsKeys.llmBaseURL) ?? "https://api.openai.com/v1"
        let configuredLLMModel = defaults.string(forKey: SettingsKeys.llmModel) ?? ""
        let configuredLLMAPIKey = ""
        let configuredPrompt = defaults.string(forKey: SettingsKeys.textProcessingPrompt) ?? PromptDefaults.textProcessing

        self.selectedASRBackend = configuredBackend
        self.selectedASRProvider = configuredASRProvider
        self.textProcessingEnabled = processingEnabled
        self.selectedTextProcessor = configuredProcessor
        self.selectedLocalTextModel = configuredLocalTextModel
        self.remoteASRBaseURL = configuredASRBaseURL
        self.remoteASRModel = configuredASRModel
        self.remoteASRAPIKey = configuredASRAPIKey
        self.remoteLLMBaseURL = configuredLLMBaseURL
        self.remoteLLMModel = configuredLLMModel
        self.remoteLLMAPIKey = configuredLLMAPIKey
        self.textProcessingPrompt = configuredPrompt
        self.isOnboarding = !UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        if let speech {
            self.speech = speech
        } else if configuredASRProvider == .openAICompatible {
            self.speech = OpenAICompatibleSpeechRecognitionService(
                baseURL: configuredASRBaseURL,
                apiKey: configuredASRAPIKey,
                model: configuredASRModel
            )
        } else {
            self.speech = QwenSpeechRecognitionService(backend: configuredBackend)
        }
        if processingEnabled && configuredProcessor == .localSpark {
            self.spark = SparkModelClient()
        }
        self.engineLabel = self.speech.engineName
        self.recorderPanel = RecorderPanelController(model: self)
        hotKey.onPress = { [weak self] in
            Task { @MainActor in self?.toggleRecording() }
        }
        hotKey.onSuppressionAvailable = { [weak self] in
            Task { @MainActor in
                guard let self, !self.isRecording, !self.isReviewing else { return }
                self.status = "准备就绪"
            }
        }
        if !hotKey.register() {
            status = "快捷键注册失败，仍可点击录音"
        } else if !hotKey.suppressesSystemFnAction {
            status = "请允许辅助功能，以关闭字符查看器"
            TextInjector.requestAccessibilityIfNeeded()
        }
        warmUpSelectedLocalModels()
    }

    var pipelineLabel: String {
        let asr = selectedASRProvider == .localQwen
            ? pipelineModelLabel(selectedASRBackend.modelDescriptor)
            : (remoteASRModel.isEmpty ? "外部 ASR" : remoteASRModel)
        guard textProcessingEnabled else { return "\(asr) → 直接粘贴" }
        let processor = selectedTextProcessor == .localSpark
            ? pipelineModelLabel(selectedLocalTextModel.descriptor)
            : (remoteLLMModel.isEmpty ? "外部 LLM" : remoteLLMModel)
        return "\(asr) → \(processor)"
    }

    private func pipelineModelLabel(_ descriptor: LocalModelDescriptor) -> String {
        LocalModelManager.isDownloaded(descriptor) ? descriptor.variant : "\(descriptor.variant) · 待下载"
    }

    func applySettings() {
        guard !isRecording && !isReviewing else { return }
        let defaults = UserDefaults.standard
        defaults.set(selectedASRProvider.rawValue, forKey: SettingsKeys.asrProvider)
        defaults.set(selectedASRBackend.rawValue, forKey: SettingsKeys.asrBackend)
        defaults.set(remoteASRBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: SettingsKeys.asrBaseURL)
        defaults.set(remoteASRModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: SettingsKeys.asrModel)
        defaults.set(textProcessingEnabled, forKey: SettingsKeys.textProcessingEnabled)
        defaults.set(selectedTextProcessor.rawValue, forKey: SettingsKeys.textProcessor)
        defaults.set(selectedLocalTextModel.rawValue, forKey: SettingsKeys.localTextModel)
        defaults.set(remoteLLMBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: SettingsKeys.llmBaseURL)
        defaults.set(remoteLLMModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: SettingsKeys.llmModel)
        let normalizedPrompt = textProcessingPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? PromptDefaults.textProcessing
            : textProcessingPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        textProcessingPrompt = normalizedPrompt
        defaults.set(normalizedPrompt, forKey: SettingsKeys.textProcessingPrompt)
        speech.cancel()
        speech = makeSpeechService()
        spark = textProcessingEnabled && selectedTextProcessor == .localSpark ? SparkModelClient() : nil
        engineLabel = speech.engineName
        status = "设置已保存"
        warmUpSelectedLocalModels()
    }

    func toggleRecording() {
        if isOnboarding && onboardingStep == .complete { return }
        if isRecording { confirmRecording() }
        else if !isReviewing { startRecording() }
    }

    func startRecording() {
        guard !isRecording && !isReviewing else { return }
        if selectedASRProvider == .localQwen && !LocalModelManager.isDownloaded(selectedASRBackend.modelDescriptor) {
            status = "请先在设置 → 模型中下载当前 ASR 模型"
            return
        }
        if textProcessingEnabled,
           selectedTextProcessor == .localSpark,
           !LocalModelManager.isDownloaded(.spark) {
            status = "请先在设置 → 模型中下载文本整理模型"
            return
        }
        if isOnboarding {
            speech.cancel()
            speech = makeSpeechService()
            spark = textProcessingEnabled && selectedTextProcessor == .localSpark ? SparkModelClient() : nil
            engineLabel = speech.engineName
            insertionTarget = nil
            onboardingStep = .recording
        } else {
            let frontmostApp = NSWorkspace.shared.frontmostApplication
            insertionTarget = TextInjector.captureTarget(application: frontmostApp)
        }
        didReceiveFinalTranscript = false
        transcript = ""
        output = ""
        isRecording = true
        status = "正在申请语音权限…"
        recorderPanel?.show()

        speech.start(localeIdentifier: selectedLanguage.id) { [weak self] text, isFinal in
            Task { @MainActor in
                guard let self else { return }
                if isFinal {
                    if self.isReviewing {
                        guard !self.didReceiveFinalTranscript else { return }
                        self.didReceiveFinalTranscript = true
                        self.transcript = text
                        self.completeConfirmedRecording()
                    } else {
                        self.transcript = text
                        self.status = "识别完成"
                    }
                } else {
                    self.transcript = text
                    self.status = "正在识别…"
                }
            }
        } onState: { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                self.isRecording = state == .recording
                if !self.isReviewing { self.status = state.message }
                self.engineLabel = self.speech.engineName
            }
        } onError: { [weak self] message in
            Task { @MainActor in
                self?.isRecording = false
                self?.isReviewing = false
                if self?.isOnboarding == true { self?.onboardingStep = .introduction }
                self?.status = message
                self?.recorderPanel?.hide()
            }
        }
    }

    func cancelRecording() {
        speech.cancel()
        isRecording = false
        isReviewing = false
        transcript = ""
        output = ""
        status = "已取消"
        insertionTarget = nil
        didReceiveFinalTranscript = false
        if isOnboarding { onboardingStep = .introduction }
        recorderPanel?.hide()
    }

    func confirmRecording() {
        guard isRecording else { return }
        speech.stop()
        isRecording = false
        isReviewing = true
        didReceiveFinalTranscript = false
        if isOnboarding { onboardingStep = .processing }
        status = "思考中…"
    }

    func transform(completion: (() -> Void)? = nil) {
        let source = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            output = ""
            status = "还没有可以整理的文字"
            completion?()
            return
        }

        guard textProcessingEnabled else {
            output = source
            status = "转写完成"
            completion?()
            return
        }

        isShaping = true
        let instruction = textProcessingPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? PromptDefaults.textProcessing
            : textProcessingPrompt
        let clientRewrite: (@escaping (Result<String, Error>) -> Void) -> Void
        switch selectedTextProcessor {
        case .localSpark:
            status = "Spark-X2.5 正在本机整理…"
            if spark == nil { spark = SparkModelClient() }
            clientRewrite = { [weak self] callback in
                guard let spark = self?.spark else {
                    callback(.failure(TextProcessingError.unavailable))
                    return
                }
                spark.rewrite(source, instruction: instruction, completion: callback)
            }
        case .openAICompatible:
            status = "外部 LLM 正在整理…"
            let client = OpenAICompatibleLLMClient(
                baseURL: remoteLLMBaseURL,
                apiKey: remoteLLMAPIKey,
                model: remoteLLMModel
            )
            clientRewrite = { callback in client.rewrite(source, instruction: instruction, completion: callback) }
        }

        clientRewrite { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isShaping = false
                switch result {
                case .success(let value) where !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                    self.output = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.status = "文本已整理"
                case .success, .failure:
                    self.output = TextTransforms.apply(source, mode: self.selectedMode)
                    self.status = "整理服务不可用，已使用本地规则整理"
                }
                completion?()
            }
        }
    }

    private func makeSpeechService() -> SpeechRecognitionServicing {
        switch selectedASRProvider {
        case .localQwen:
            return QwenSpeechRecognitionService(backend: selectedASRBackend)
        case .openAICompatible:
            return OpenAICompatibleSpeechRecognitionService(
                baseURL: remoteASRBaseURL,
                apiKey: remoteASRAPIKey,
                model: remoteASRModel
            )
        }
    }

    private func warmUpSelectedLocalModels() {
        if selectedASRProvider == .localQwen,
           LocalModelManager.isDownloaded(selectedASRBackend.modelDescriptor) {
            speech.warmUp()
        }
        if textProcessingEnabled,
           selectedTextProcessor == .localSpark,
           LocalModelManager.isDownloaded(.spark) {
            spark?.warmUp()
        }
    }

    private func completeConfirmedRecording() {
        status = "思考中…"
        transform { [weak self] in
            guard let self else { return }
            self.isReviewing = false
            self.recorderPanel?.hide()
            if self.isOnboarding {
                self.onboardingStep = .complete
                self.status = "初始化完成"
            } else {
                self.insertOutput()
            }
        }
    }

    func finishOnboarding() {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "hasCompletedOnboarding")
        defaults.set(selectedASRProvider.rawValue, forKey: SettingsKeys.asrProvider)
        defaults.set(selectedASRBackend.rawValue, forKey: SettingsKeys.asrBackend)
        defaults.set(textProcessingEnabled, forKey: SettingsKeys.textProcessingEnabled)
        defaults.set(selectedTextProcessor.rawValue, forKey: SettingsKeys.textProcessor)
        defaults.set(selectedLocalTextModel.rawValue, forKey: SettingsKeys.localTextModel)
        isOnboarding = false
        onboardingStep = .introduction
        transcript = ""
        output = ""
        status = "准备就绪"
    }

    func insertOutput() {
        let value = output.isEmpty ? transcript : output
        guard !value.isEmpty else {
            status = "还没有可以插入的文字"
            return
        }
        if let insertionTarget { TextInjector.restore(insertionTarget) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            if TextInjector.paste(value) {
                self.status = "已插入到当前应用"
            } else {
                self.status = "请在系统设置中允许辅助功能权限"
            }
        }
    }

    func copyOutput() {
        let value = output.isEmpty ? transcript : output
        guard !value.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        status = "已复制"
    }

    func clear() {
        transcript = ""
        output = ""
        isRecording = false
        isReviewing = false
        isShaping = false
        insertionTarget = nil
        didReceiveFinalTranscript = false
        status = "已清空"
        recorderPanel?.hide()
    }
}

private enum TextProcessingError: LocalizedError {
    case unavailable
    var errorDescription: String? { "文本整理服务不可用" }
}

private extension RecognitionState {
    var message: String {
        switch self {
        case .idle: return "准备就绪"
        case .requestingPermission: return "正在申请语音权限…"
        case .recording: return "正在聆听…"
        case .finishing: return "正在完成识别…"
        }
    }
}
