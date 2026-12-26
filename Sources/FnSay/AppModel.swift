import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum OnboardingStep { case introduction, recording, processing, complete }
    enum Mode { case clean, concise, formal, bullets }
    enum Stage { case idle, requesting, recording, transcribing, shaping, inserting }

    struct Language: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static let languages = [
        Language(id: "auto", name: "自动识别"),
        Language(id: "zh-CN", name: "中文"),
        Language(id: "en-US", name: "English")
    ]
    var onboardingPhrase: String {
        switch selectedLanguage.id {
        case "en-US": return "Hello, FnSay. This is my first voice note."
        default: return "你好，FnSay，请帮我把这段话整理成清晰的文字。"
        }
    }

    let models = LocalModelManager()
    @Published var services: ServiceSettings
    @Published private var preferredLanguage: Language
    var selectedLanguage: Language {
        get { availableLanguages.contains(preferredLanguage) ? preferredLanguage : availableLanguages[0] }
        set {
            guard !isBusy, availableLanguages.count > 1, availableLanguages.contains(newValue) else { return }
            preferredLanguage = newValue
            defaults.set(newValue.id, forKey: SettingsKeys.language)
        }
    }
    @Published private(set) var dictationLanguage: Language?
    @Published private(set) var resultMode: OutputMode?
    var availableLanguages: [Language] {
        Self.languages.filter { services.speechModel?.englishOnly != true || $0.id == "en-US" }
    }
    @Published var transcript = ""
    @Published var output = ""
    @Published var status = "准备就绪"
    @Published var timing = ""
    @Published private(set) var timingDetail: String?
    @Published var stage: Stage = .idle
    @Published var isOnboarding: Bool
    @Published var onboardingStep: OnboardingStep = .introduction
    @Published var recordingSince = Date()
    @Published var insertionTarget: TextInjector.Target?
    @Published private(set) var insertionFailure: TextInjector.Failure?
    @Published private(set) var permissions: DictationPermissions
    @Published private(set) var shortcutAvailable: Bool
    @Published private(set) var cleanupNotice: String?
    @Published private(set) var translationFailed = false
    var isRecording: Bool { stage == .recording }
    var isBusy: Bool { stage != .idle }
    var isReviewing: Bool { stage == .transcribing || stage == .shaping || stage == .inserting }
    var targetName: String { insertionTarget?.name ?? "原应用" }
    var canRetry: Bool {
        permissions.accessibility && insertionTarget?.application.isTerminated == false && !output.isEmpty && !isBusy
    }
    var insertionHint: String? {
        guard let insertionFailure else { return nil }
        if insertionFailure == .accessibility && permissions.accessibility {
            return "已开启辅助功能，可重试插入"
        }
        return insertionFailure.reason
    }
    var headerStatus: String {
        guard !isBusy, status == "准备就绪" else { return status }
        if !permissions.ready { return "需要授权" }
        if !shortcutAvailable { return "Fn 暂不可用，可点击录音" }
        return missingModel == nil ? status : "模型待下载"
    }
    var actionTitle: String {
        switch stage {
        case .idle: return "开始口述"
        case .requesting: return "等待麦克风…"
        case .recording: return "完成口述"
        case .transcribing: return "正在转写…"
        case .shaping: return services.outputMode.isTranslation ? "正在\(services.outputMode.name)…" : "正在整理…"
        case .inserting: return "正在粘贴…"
        }
    }
    var missingModel: LocalModelDescriptor? {
        services.requiredModels.first { models.state(for: $0) != .downloaded }
    }

    private let defaults: UserDefaults
    private let hotKey = GlobalHotKey()
    private let readPermissions: () -> DictationPermissions
    private let injector: TextInjector
    private var refreshScheduled = false
    // @StateObject constructs this model during a SwiftUI graph update. Attaching
    // another hosting view there can re-enter layout. Wait for a recording action.
    private lazy var recorderPanel: RecorderPanelController? = interactive ? RecorderPanelController(model: self) : nil
    private var speech: SpeechRecognitionServicing
    private var localText: LocalTextModelClient?
    private var remoteRewrite: URLSessionDataTask?
    private var session = UUID()
    private var stoppedAt = 0.0
    private var transcribedAt = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private let interactive: Bool

    init(defaults: UserDefaults = .standard, speech: SpeechRecognitionServicing? = nil,
         readPermissions: @escaping () -> DictationPermissions = DictationPermissions.current,
         injector: TextInjector = .system) {
        self.defaults = defaults
        self.interactive = speech == nil
        self.readPermissions = readPermissions
        let initialPermissions = readPermissions()
        self.permissions = initialPermissions
        self.shortcutAvailable = initialPermissions.accessibility
        self.injector = injector
        let config = ServiceSettings.load(from: defaults)
        services = config
        let languageID = defaults.string(forKey: SettingsKeys.language)
        preferredLanguage = Self.languages.first { $0.id == (languageID == "zh-HK" ? "zh-CN" : languageID) } ?? Self.languages[0]
        if languageID == "zh-HK" { defaults.set("zh-CN", forKey: SettingsKeys.language) }
        isOnboarding = !defaults.bool(forKey: "hasCompletedOnboarding")
        self.speech = speech ?? Self.makeSpeechService(config)
        guard interactive else { return }
        hotKey.onPress = { [weak self] in
            Task { @MainActor in self?.toggleRecording() }
        }
        refreshPermissions()
        models.onAvailabilityChange = { [weak self] in self?.prepareModels() }
        prepareModels()
    }

    func refreshPermissions() {
        let current = readPermissions()
        if permissions != current {
            if permissions.microphone != .authorized && current.microphone == .authorized && !isBusy && output.isEmpty {
                status = "准备就绪"
            }
            permissions = current
        }
        if interactive { hotKey.updateRegistration(accessibility: current.accessibility) }
        let available = interactive ? hotKey.suppressesSystemFnAction : current.accessibility
        if shortcutAvailable != available { shortcutAvailable = available }
        // The floating panel may be the only visible window. Refresh even if
        // the user grants access in System Settings without activating FnSay.
        guard interactive, !refreshScheduled, !shortcutAvailable || current.microphone == .denied else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.refreshScheduled = false
            self?.refreshPermissions()
        }
    }

    private static func makeSpeechService(_ config: ServiceSettings) -> SpeechRecognitionServicing {
        if config.speechModel != nil {
            return QwenSpeechRecognitionService(backend: config.selectedASRBackend)
        }
        return OpenAICompatibleSpeechRecognitionService(
            baseURL: config.remoteASRBaseURL, apiKey: config.remoteASRAPIKey, model: config.remoteASRModel
        )
    }

    func applySettings(_ config: ServiceSettings) {
        guard !isBusy, !models.managingStorage else { return }
        if interactive && config.speechModel == nil {
            speech.cancel()
            speech = Self.makeSpeechService(config)
        }
        services = config
        services.textProcessingPrompt = PromptDefaults.normalized(config.textProcessingPrompt)
        services.save(to: defaults)
        prepareModels()
        status = "设置已保存"
    }

    func prepareModels() {
        guard interactive, !isBusy else { return }
        // Retain warm workers across onboarding, prompt edits and other unrelated changes.
        let local = speech as? QwenSpeechRecognitionService
        if let descriptor = services.speechModel {
            let available = models.state(for: descriptor) == .downloaded
            if local?.backend != services.selectedASRBackend || !available {
                speech.cancel()
                speech = Self.makeSpeechService(services)
            }
            if available { speech.warmUp() }
        }
        if let variant = services.localTextModel, models.state(for: variant.descriptor) == .downloaded {
            if localText?.variant != variant { localText = LocalTextModelClient(variant: variant) }
            localText?.warmUp()
        } else {
            localText = nil
        }
    }

    func toggleRecording() {
        if isOnboarding && onboardingStep == .complete { return }
        switch stage {
        case .idle: startRecording()
        case .recording: confirmRecording()
        case .requesting: cancelRecording()
        default: break
        }
    }

    func startRecording() {
        guard !isBusy else { return }
        guard !models.managingStorage else {
            status = "正在清理模型缓存，请稍后再试"
            return
        }
        if let missingModel {
            status = "请先下载 \(missingModel.variant)"
            return
        }
        refreshPermissions()
        guard !permissions.microphoneBlocked else {
            status = "无法录音，请检查麦克风权限"
            return
        }
        prepareModels()
        clear()
        let language = selectedLanguage
        dictationLanguage = language
        let id = session
        if !isOnboarding, interactive, let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            insertionTarget = TextInjector.captureTarget(application: app)
        }
        stage = .requesting
        status = "正在请求麦克风权限…"
        recorderPanel?.show()
        speech.start(localeIdentifier: language.id) { [weak self] text, final in
            Task { @MainActor in
                guard let self, self.session == id, final, self.stage == .transcribing else { return }
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else {
                    self.fail("没有听清，请再试一次")
                    return
                }
                self.transcribedAt = self.now
                self.timingDetail = self.speech.lastTiming?.detail(total: self.transcribedAt - self.stoppedAt)
                self.transcript = value
                self.process(value, id: id, language: language)
            }
        } onState: { [weak self] state in
            Task { @MainActor in
                guard let self, self.session == id, state == .recording, self.stage == .requesting else { return }
                self.refreshPermissions()
                self.recordingSince = Date()
                self.stage = .recording
                self.status = "正在聆听"
                if self.isOnboarding { self.onboardingStep = .recording }
            }
        } onError: { [weak self] message in
            Task { @MainActor in
                guard let self, self.session == id else { return }
                self.refreshPermissions()
                self.fail(message)
            }
        }
    }

    func confirmRecording() {
        guard isRecording else { return }
        stoppedAt = now
        stage = .transcribing
        status = actionTitle
        if isOnboarding { onboardingStep = .processing }
        speech.stop()
    }

    func cancelRecording() {
        guard isBusy else { return }
        fail("已取消")
    }

    private func fail(_ message: String) {
        remoteRewrite?.cancel()
        remoteRewrite = nil
        speech.cancel()
        stage = .idle
        clear()
        if isOnboarding { onboardingStep = .introduction }
        status = message
        recorderPanel?.hide()
    }

    private func process(_ source: String, id: UUID, language: Language) {
        let mode = services.outputMode
        resultMode = mode
        if mode == .original || (mode.isTranslation && !TextTransforms.needsTranslation(source, mode: mode)) {
            resultMode = .original
            finish(source)
            return
        }
        stage = .shaping
        status = actionTitle
        let instruction = services.instruction(for: source, locale: language.id)
        let completion: (Result<String, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self, self.session == id, self.stage == .shaping else { return }
                let text = (try? result.get())?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if mode.isTranslation {
                    guard TextTransforms.validTranslation(source: source, result: text, mode: mode) else {
                        self.cleanupNotice = "翻译未完成，以下是原文，未自动粘贴。"
                        self.translationFailed = true
                        self.resultMode = .original
                        self.finish(source)
                        return
                    }
                    self.finish(text)
                } else if !text.isEmpty {
                    if TextTransforms.changedLanguage(source: source, result: text) {
                        self.cleanupNotice = "整理改变了原文语言，已保留原始转写"
                        self.resultMode = .original
                        self.finish(source)
                    } else {
                        self.finish(text)
                    }
                } else {
                    self.cleanupNotice = "整理服务不可用，已改用轻量整理"
                    self.finish(TextTransforms.lightCleanup(source))
                }
            }
        }
        switch services.processor {
        case .rules:
            finish(TextTransforms.lightCleanup(source))
        case .spokenly, .localSpark:
            guard let localText, localText.variant == services.localTextModel else {
                completion(.failure(LocalTextModelClient.ClientError.runtimeUnavailable))
                return
            }
            localText.rewrite(source, instruction: instruction, completion: completion)
        case .openAICompatible:
            let client = OpenAICompatibleLLMClient(
                baseURL: services.remoteLLMBaseURL, apiKey: services.remoteLLMAPIKey, model: services.remoteLLMModel
            )
            remoteRewrite = client.rewrite(source, instruction: instruction, completion: completion)
        }
    }

    func useTranscript() {
        guard stage == .shaping else { return }
        remoteRewrite?.cancel()
        resultMode = .original
        finish(transcript)
    }

    private func finish(_ value: String) {
        session = UUID()
        remoteRewrite = nil
        output = value
        timing = String(format: "转写 %.2f 秒", transcribedAt - stoppedAt)
        if stage == .shaping {
            let action = services.outputMode.isTranslation ? "翻译" : "整理"
            timing += String(format: "  ·  \(action) %.2f 秒", now - transcribedAt)
        }
        stage = .idle
        if translationFailed {
            status = "翻译未完成，已保留原文"
            insertionTarget = nil
            if isOnboarding { onboardingStep = .complete }
            let completedSession = session
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.session == completedSession else { return }
                self.recorderPanel?.hide()
            }
            return
        }
        if !isOnboarding, insertionTarget != nil {
            insertOutput()
            return
        }
        recorderPanel?.hide()
        if isOnboarding {
            onboardingStep = .complete
            status = "测试完成"
        } else {
            status = "口述完成，可编辑或复制"
        }
    }

    func finishOnboarding() {
        guard !isBusy else { return }
        defaults.set(true, forKey: "hasCompletedOnboarding")
        services.save(to: defaults)
        isOnboarding = false
        onboardingStep = .introduction
        clear()
    }

    func insertOutput() {
        guard !isBusy, !output.isEmpty, let target = insertionTarget else { return }
        refreshPermissions()
        guard permissions.accessibility else { return insertionFailed(.accessibility) }
        guard !target.application.isTerminated else { return insertionFailed(.targetUnavailable) }
        insertionFailure = nil
        stage = .inserting
        status = actionTitle
        let id = session
        let value = output
        let paste = { [weak self] in
            guard let self, self.session == id, self.stage == .inserting else { return }
            switch self.injector.paste(value, target) {
            case .success:
                self.stage = .idle
                self.status = "已发送粘贴指令"
                self.recorderPanel?.hide()
            case .failure(let error):
                self.refreshPermissions()
                self.insertionFailed(error)
            }
        }
        // Fn and the nonactivating panel normally leave the destination in front.
        if injector.restore(target) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { paste() }
        } else {
            paste()
        }
    }

    private func insertionFailed(_ failure: TextInjector.Failure) {
        stage = .idle
        insertionFailure = failure
        status = "未插入，文字已保留"
        recorderPanel?.show()
    }

    func dismissPanel() { recorderPanel?.hide() }

    func copyOutput() {
        guard !output.isEmpty else { return }
        guard injector.copy(output) else {
            status = "无法复制，请手动选择文字"
            return
        }
        status = "已复制"
        if insertionFailure != nil { dismissPanel() }
    }

    func clear() {
        guard !isBusy else { return }
        session = UUID()
        transcript = ""
        output = ""
        timing = ""
        timingDetail = nil
        if translationFailed || insertionFailure != nil { dismissPanel() }
        insertionFailure = nil
        translationFailed = false
        cleanupNotice = nil
        dictationLanguage = nil
        resultMode = nil
        insertionTarget = nil
        status = "准备就绪"
    }
}
