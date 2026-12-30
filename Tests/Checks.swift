import AppKit
import SwiftUI

private final class FakeSpeech: SpeechRecognitionServicing {
    let engineName = "test"
    let isOnDeviceRecognitionAvailable = true
    var transcript: ((String, Bool) -> Void)?
    var state: ((RecognitionState) -> Void)?
    var lastTiming: RecognitionTiming?
    var locale = ""
    func start(localeIdentifier: String, onTranscript: @escaping (String, Bool) -> Void,
               onState: @escaping (RecognitionState) -> Void, onError: @escaping (String) -> Void) {
        locale = localeIdentifier
        transcript = onTranscript
        state = onState
    }
    func stop() {}
    func cancel() {}
}

@main
struct Checks {
    static func checkRebrand() throws {
        let domain = "io.github.daidai-study.fnsay.tests.\(UUID())"
        let legacy = domain + ".previous"
        let preferences = UserDefaults(suiteName: domain)!
        defer {
            preferences.removePersistentDomain(forName: legacy)
            preferences.removePersistentDomain(forName: domain)
        }
        preferences.setPersistentDomain([
            SettingsKeys.language: "zh-CN", SettingsKeys.modelDownloadSource: "automatic",
            "hasCompletedOnboarding": true, "unrelated": "ignore",
        ], forName: legacy)
        preferences.set("en-US", forKey: SettingsKeys.language)
        SettingsKeys.importLegacySettings(into: preferences, domain: legacy)
        precondition(preferences.string(forKey: SettingsKeys.language) == "en-US")
        precondition(preferences.string(forKey: SettingsKeys.modelDownloadSource) == "automatic")
        precondition(preferences.bool(forKey: "hasCompletedOnboarding"))
        precondition(preferences.object(forKey: "unrelated") == nil)
        preferences.removeObject(forKey: SettingsKeys.modelDownloadSource)
        SettingsKeys.importLegacySettings(into: preferences, domain: legacy)
        precondition(preferences.object(forKey: SettingsKeys.modelDownloadSource) == nil)

        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        let current = base.appendingPathComponent(".cache/fnsay/models", isDirectory: true)
        let previous = base.appendingPathComponent(".cache/open-typeless/models", isDirectory: true)
        precondition(LocalModelManager.modelCacheRoot(home: base, environment: [:]) == current)
        try files.createDirectory(at: previous, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: base) }
        precondition(LocalModelManager.modelCacheRoot(home: base, environment: [:]) == previous)
        try files.createDirectory(at: current, withIntermediateDirectories: true)
        precondition(LocalModelManager.modelCacheRoot(home: base, environment: [:]) == current)
        let overrides = ["FNSAY_MODEL_CACHE": base.path, "OPEN_TYPELESS_MODEL_CACHE": previous.path]
        precondition(LocalModelManager.modelCacheRoot(home: base, environment: overrides).path == base.path)
        print("Passed: FnSay preferences and model cache compatibility")
    }

    @MainActor
    static func main() async throws {
        try checkRebrand()
        try checkModelStorage()
        let suite = "io.github.daidai-study.fnsay.tests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let speech = FakeSpeech()
        let timing = RecognitionTiming(audio: 4.16, stop: 0.02, worker: 8.70, audioRead: 0.05, prefetch: "partial")
        let detail = timing.detail(total: 8.92)
        precondition(detail.contains("4.16") && detail.contains("0.20") && detail.contains("8.65"))
        precondition(detail.contains("0.05") && detail.contains("未完成"))
        let fallback = RecognitionTiming(audio: 4.16, stop: 0.02, worker: 8.70).detail(total: 8.92)
        precondition(fallback.contains("8.70") && !fallback.contains("预读"))
        let slow = RecognitionTiming(audio: 6.30, stop: 0.01, worker: 5.32, audioRead: 0.09,
                                     prefetch: "partial", prefetchPercent: 42, prefetchSeconds: 6.28)
        let slowDetail = slow.detail(total: 5.34)
        precondition(slowDetail.contains("42% · 6.28 秒"))
        precondition(slowDetail.contains("模型识别 5.23 秒") && slowDetail.contains("等待与通信 0.01 秒"))
        let complete = RecognitionTiming(audio: 6.30, stop: 0.01, worker: 0.34, audioRead: 0.04,
                                         prefetch: "completed", prefetchPercent: 100, prefetchSeconds: 3.22)
        precondition(complete.detail(total: 0.36).contains("100% · 3.22 秒"))
        precondition(!timing.detail(total: 8.71).contains("-0.01"))
        try await checkPermissionRecovery()
        let model = AppModel(defaults: defaults, speech: speech, readPermissions: {
            DictationPermissions(microphone: .authorized, accessibility: true)
        })
        if ProcessInfo.processInfo.environment["FNSAY_CHECK_WORKERS"] == "1" {
            try await checkWorkers()
        }
        let english = AppModel.languages.first { $0.id == "en-US" }!
        let mandarin = AppModel.languages.first { $0.id == "zh-CN" }!
        let phrase = "Hello, what is your name?"
        let translated = "你好，请问你的名字是什么？"
        precondition(model.selectedLanguage.id == "auto" && model.services == ServiceSettings())
        precondition(model.services.outputMode == .cleanup && model.services.speechModel == .cohereFull)
        precondition(model.services.processor == .spokenly && model.services.localTextModel == .spokenly)
        precondition(model.services.instruction(for: phrase, locale: "auto").isEmpty)
        precondition(model.availableLanguages.map(\.id) == ["auto", "zh-CN", "en-US"])
        defaults.set("zh-HK", forKey: SettingsKeys.language)
        precondition(AppModel(defaults: defaults, speech: speech).selectedLanguage == mandarin)
        precondition(defaults.string(forKey: SettingsKeys.language) == mandarin.id)
        model.selectedLanguage = mandarin
        for backend in LocalASRBackend.allCases {
            model.services.selectedASRBackend = backend
            if backend == .whisperEnglish || backend == .phonon2 {
                precondition(model.availableLanguages == [english] && model.selectedLanguage == english)
            } else {
                precondition(model.availableLanguages == AppModel.languages && model.selectedLanguage == mandarin)
            }
        }
        let descriptors = LocalASRBackend.allCases.map(\.modelDescriptor)
        precondition(Set(descriptors) == Set(LocalModelDescriptor.allCases.filter { !$0.isTextModel }))
        precondition(LocalModelDescriptor.spokenly.modelID == "cserb/Spokenly-Cleanup-1-MLX-8bit")
        precondition(LocalModelDescriptor.spokenly.environmentName == LocalModelDescriptor.spark.environmentName)
        precondition(Set(descriptors.map(\.modelID)).count == descriptors.count)
        let full = LocalASRBackend.cohereFull
        precondition(full.engine == "cohere" && full.modelDescriptor == .cohereFull)
        precondition(full.modelDescriptor.modelID == "mlx-community/cohere-transcribe-2.0-8bit")
        precondition(full.modelDescriptor.modelScopeID == full.modelDescriptor.modelID)
        let tiny = LocalASRBackend.tinyASR
        precondition(tiny.engine == "tinyasr" && tiny.modelDescriptor == .tinyASR)
        precondition(tiny.modelDescriptor.modelID == "TelegramMessenger/TinyASR")
        precondition(LocalModelManager.modelRoot(for: .cohereFull) != LocalModelManager.modelRoot(for: .cohereNano))
        model.services.selectedASRBackend = full
        precondition(model.selectedLanguage == mandarin && model.services.outputMode == .cleanup)
        model.services = ServiceSettings()
        model.selectedLanguage = AppModel.languages[0]
        precondition(TextTransforms.changedLanguage(source: phrase, result: translated))
        precondition(TextTransforms.changedLanguage(source: phrase, result: "你好，FnSay。"))
        precondition(TextTransforms.changedLanguage(source: translated, result: phrase))
        precondition(!TextTransforms.changedLanguage(source: "Hello 你好", result: "Hello，你好！"))
        precondition(TextTransforms.changedLanguage(source: "Hello 你好", result: "你好！"))
        precondition(TextTransforms.changedLanguage(source: "Hello 你好", result: "Hello!"))
        precondition(TextTransforms.validTranslation(source: phrase, result: translated, mode: .toChinese))
        precondition(!TextTransforms.validTranslation(source: phrase, result: phrase, mode: .toChinese))
        precondition(!TextTransforms.validTranslation(source: translated, result: "中文", mode: .toEnglish))
        precondition(!TextTransforms.needsTranslation(phrase, mode: .toEnglish))
        precondition(TextTransforms.needsTranslation("Hello 你好", mode: .toEnglish))
        precondition(!TextTransforms.changedLanguage(source: "123", result: "123."))
        precondition(!TextTransforms.changedLanguage(source: phrase, result: phrase))
        defaults.set(PromptDefaults.legacyChinese, forKey: SettingsKeys.textProcessingPrompt)
        let migrated = ServiceSettings.load(from: defaults)
        precondition(migrated.textProcessingPrompt == PromptDefaults.textProcessing)
        precondition(PromptDefaults.instruction(migrated.textProcessingPrompt, locale: english.id).contains("Keep it in English"))
        let custom = "Keep technical terms, including product names."
        defaults.set(custom, forKey: SettingsKeys.textProcessingPrompt)
        precondition(PromptDefaults.instruction(ServiceSettings.load(from: defaults).textProcessingPrompt, locale: english.id) == custom)
        if ProcessInfo.processInfo.environment["FNSAY_SNAPSHOTS"] != nil {
            _ = NSApplication.shared
            try snapshot(ContentView(), model: model, name: "setup")
            model.isOnboarding = false
            try snapshot(ContentView(), model: model, name: "home")
            try snapshot(ContentView(), model: model, name: "small", width: 720, height: 520)
            model.services.selectedASRBackend = .cohereFull
            try snapshot(ContentView(), model: model, name: "cohere-full", width: 720, height: 520)
            try snapshot(SettingsView(), model: model, name: "cohere-full-settings", width: 620, height: 550)
            model.services.selectedASRBackend = .cohereNano
            try snapshot(ContentView(), model: model, name: "new-models")
            try snapshot(SettingsView(), model: model, name: "cohere-settings", width: 620, height: 550)
            model.services.selectedASRBackend = .phonon2
            try snapshot(ContentView(), model: model, name: "phonon", width: 720, height: 520)
            model.services.selectedASRBackend = .tinyASR
            try snapshot(ContentView(), model: model, name: "tinyasr", width: 720, height: 520)
            model.services.selectedASRBackend = .whisperEnglish
            model.services.outputMode = .toChinese
            try snapshot(ContentView(), model: model, name: "translation", width: 720, height: 520)
            try snapshot(SettingsView(), model: model, name: "translation-settings", width: 620, height: 550)
            model.services = ServiceSettings()
            model.stage = .requesting
            let panel = RecorderPanelController(model: model)
            let overlay = panel.window!.contentView!
            overlay.layoutSubtreeIfNeeded()
            precondition(overlay.bounds.size == RecorderOverlayView.size)
            model.stage = .recording
            model.status = "正在聆听"
            model.recordingSince = Date(timeIntervalSinceNow: -8)
            try snapshot(ContentView(), model: model, name: "recording")
            try capture(overlay, name: "overlay")
            model.stage = .transcribing
            try capture(overlay, name: "overlay-transcribing")
            model.stage = .shaping
            try capture(overlay, name: "overlay-shaping")
            panel.hide()
            precondition(overlay.bounds.size == RecorderOverlayView.size && panel.window?.isVisible == false)
            print("Passed: native recorder panel attachment and layout across recording stages")
            model.stage = .idle
            model.status = "口述完成，可编辑或复制"
            model.transcript = "嗯，我们今天先把语音输入的流程走一遍。"
            model.output = TextTransforms.lightCleanup(model.transcript)
            model.timing = "转写 0.68 秒  ·  整理 0.00 秒"
            try snapshot(ContentView(), model: model, name: "result")
            try snapshot(SettingsView(), model: model, name: "settings", width: 680, height: 620)
            await model.models.refreshStorage()
            try snapshot(SettingsView(page: .models), model: model, name: "models", width: 680, height: 620)
            try snapshot(SettingsView(page: .models), model: model, name: "models-small", width: 620, height: 550)
            model.clear()
            let local = model.services
            model.services.selectedASRProvider = .openAICompatible
            try snapshot(ContentView(), model: model, name: "remote")
            try snapshot(SettingsView(), model: model, name: "remote-settings", width: 620, height: 550)
            model.services = local
        }
        var config = ServiceSettings()
        precondition(config.privacyLabel.contains("本机"))
        precondition(ServiceSettings.load(from: defaults).selectedASRBackend == .cohereFull)
        defaults.set(false, forKey: SettingsKeys.textProcessingEnabled)
        precondition(ServiceSettings.load(from: defaults).outputMode == .original)
        defaults.set("localQwen", forKey: SettingsKeys.asrProvider)
        defaults.set("mlx8bit", forKey: SettingsKeys.asrBackend)
        defaults.set(true, forKey: SettingsKeys.textProcessingEnabled)
        defaults.set("localSpark", forKey: SettingsKeys.textProcessor)
        defaults.set("sparkX25", forKey: SettingsKeys.localTextModel)
        let legacy = ServiceSettings.load(from: defaults)
        precondition(legacy.speechModel == .qwenMLX8Bit && legacy.localTextModel == .spark(.sparkX25))
        precondition(legacy.outputMode == .cleanup)
        var upgraded = legacy
        upgraded.outputMode = .toEnglish
        upgraded.processor = .openAICompatible
        upgraded.useRecommendedCombination()
        precondition(upgraded.speechModel == .cohereFull && upgraded.localTextModel == .spokenly)
        precondition(upgraded.textProcessingPrompt == custom && upgraded.sparkPrecision == .sparkX25)
        upgraded.save(to: defaults)
        precondition(ServiceSettings.load(from: defaults) == upgraded)
        upgraded.outputMode = .toChinese
        precondition(upgraded.processor == .openAICompatible && upgraded.localTextModel == nil)
        upgraded.processor = .spokenly
        precondition(upgraded.localTextModel == .spark(.sparkX25))
        upgraded.outputMode = .cleanup
        precondition(upgraded.localTextModel == .spokenly)
        for backend in [LocalASRBackend.cohereNano, .tinyASR, .cohereFull, .cohereNano] {
            config.selectedASRBackend = backend
            model.applySettings(config)
            let saved = ServiceSettings.load(from: defaults)
            precondition(saved.selectedASRBackend == backend && saved == config)
        }
        config.selectedASRBackend = .whisperEnglish
        model.applySettings(config)
        precondition(model.selectedLanguage == english && AppModel(defaults: defaults, speech: speech).selectedLanguage == english)
        config.selectedASRBackend = .whisperBase
        model.applySettings(config)
        precondition(model.selectedLanguage.id == "auto")
        config.outputMode = .cleanup
        config.processor = .localSpark
        precondition(config.instruction(for: phrase, locale: "auto").contains("Keep it in English"))
        config.processor = .openAICompatible
        config.outputMode = .toChinese
        precondition(config.processor == .localSpark && config.processorOptions == [.localSpark, .openAICompatible])
        precondition(config.localTextModel == .spark(.sparkFast) && config.isLocalOnly)
        config.processor = .openAICompatible
        precondition(!config.isLocalOnly && config.privacyLabel.contains("翻译"))
        config.save(to: defaults)
        precondition(ServiceSettings.load(from: defaults) == config)
        config.outputMode = .original
        precondition(config.isLocalOnly && config.localTextModel == nil)
        config.selectedASRProvider = .openAICompatible
        config.remoteASRAPIKey = "test-only"
        config.outputMode = .cleanup
        config.selectedTextProcessor = .rules
        model.applySettings(config)
        precondition(ServiceSettings.load(from: defaults).remoteASRAPIKey.isEmpty)
        precondition(config.privacyLabel.contains("录音将发送"))
        precondition(!model.availableLanguages.contains(where: { $0.id == "zh-HK" }))
        precondition(TextTransforms.lightCleanup("嗯，呃，那个就是我的。\n啊？") == "那个就是我的。\n啊？")
        precondition(TextTransforms.lightCleanup("请说嗯，别说啊。") == "请说嗯，别说啊。")
        model.isOnboarding = false
        var original = config
        original.outputMode = .original
        model.applySettings(original)
        model.toggleRecording()
        precondition(speech.locale == "auto")
        speech.state?(.recording)
        await Task.yield()
        model.confirmRecording()
        speech.lastTiming = timing
        speech.transcript?("嗯，Hello 你好", true)
        await Task.yield()
        precondition(model.output == "嗯，Hello 你好" && model.resultMode == .original)
        precondition(model.timingDetail?.contains("4.16") == true)
        if ProcessInfo.processInfo.environment["FNSAY_SNAPSHOTS"] != nil {
            try snapshot(ContentView(), model: model, name: "timing-detail", width: 720, height: 520)
        }
        speech.lastTiming = nil
        model.applySettings(config)
        model.toggleRecording()
        precondition(model.timingDetail == nil)
        let old = speech.transcript
        model.cancelRecording()
        speech.state?(.recording)
        await Task.yield()
        precondition(!model.isBusy)
        model.toggleRecording()
        speech.state?(.recording)
        await Task.yield()
        precondition(model.isRecording)
        model.confirmRecording()
        old?("旧结果", true)
        await Task.yield()
        precondition(model.stage == .transcribing && model.output.isEmpty)
        speech.transcript?("嗯，测试。", true)
        speech.transcript?("重复回调", true)
        await Task.yield()
        precondition(!model.isBusy && model.output == "测试。" && !model.timing.isEmpty)
        model.toggleRecording()
        speech.state?(.recording)
        await Task.yield()
        model.confirmRecording()
        model.cancelRecording()
        speech.transcript?("不应显示", true)
        await Task.yield()
        precondition(!model.isBusy && model.output.isEmpty)
        // Simulate the user bypassing a pending rewrite. The speech callback
        // may still arrive afterwards, but must not replace the output.
        model.transcript = "保留原文"
        model.stage = .shaping
        model.useTranscript()
        speech.transcript?("迟到的结果", true)
        await Task.yield()
        precondition(!model.isBusy && model.output == "保留原文")
        model.selectedLanguage = english
        model.toggleRecording()
        precondition(speech.locale == english.id && model.dictationLanguage == english)
        speech.state?(.recording)
        await Task.yield()
        model.confirmRecording()
        speech.transcript?(phrase, true)
        await Task.yield()
        precondition(model.output == phrase && !model.isBusy)
        if ProcessInfo.processInfo.environment["FNSAY_SNAPSHOTS"] != nil {
            model.services.selectedASRProvider = .local
            model.services.selectedASRBackend = .senseVoice
            model.services.selectedTextProcessor = .localSpark
            model.services.sparkPrecision = .sparkX25
            try snapshot(ContentView(), model: model, name: "english-result")
            model.services = config
        }
        model.selectedLanguage = mandarin
        precondition(model.dictationLanguage == english && model.output == phrase)
        precondition(model.resultMode == .cleanup)
        // Invalid external configuration fails locally, without any network call.
        config.outputMode = .toChinese
        config.remoteLLMBaseURL = ""
        model.applySettings(config)
        precondition(model.resultMode == .cleanup)
        for source in [translated, phrase] {
            model.toggleRecording()
            speech.state?(.recording)
            await Task.yield()
            model.confirmRecording()
            speech.transcript?(source, true)
            for _ in 0..<10 where model.isBusy { await Task.yield() }
            precondition(!model.isBusy && model.output == source)
            if source == phrase {
                precondition(model.translationFailed && model.cleanupNotice != nil && model.resultMode == .original && model.insertionTarget == nil)
                if ProcessInfo.processInfo.environment["FNSAY_SNAPSHOTS"] != nil {
                    let panel = RecorderPanelController(model: model)
                    try capture(panel.window!.contentView!, name: "overlay-translation-failure")
                }
            } else {
                precondition(!model.translationFailed && model.cleanupNotice == nil && !model.timing.contains("翻译"))
            }
        }
        print("Passed: language selection, migration, custom instructions, translation guard")
        model.isOnboarding = true
        model.toggleRecording()
        precondition(speech.locale == mandarin.id && model.dictationLanguage == mandarin)
        speech.state?(.recording)
        await Task.yield()
        model.confirmRecording()
        speech.transcript?("  ", true)
        await Task.yield()
        precondition(model.onboardingStep == .introduction && !model.isBusy)
        print("Passed: settings migration, privacy, cleanup, cancellation, skip, duplicate callbacks, empty speech")
    }

    @MainActor
    static func checkPermissionRecovery() async throws {
        let suite = "io.github.daidai-study.fnsay.tests.permissions.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        var permissions = DictationPermissions(microphone: .notDetermined, accessibility: false)
        let speech = FakeSpeech()
        var attempts: [String] = []
        var copies: [String] = []
        var restored = 0
        var result: Result<Void, TextInjector.Failure> = .success(())
        let injector = TextInjector(restore: { _ in restored += 1; return false }, paste: { text, _ in
            attempts.append(text)
            return result
        }, copy: { copies.append($0); return true })
        // The CLI probe also uses NSRunningApplication.current as the simulated
        // editor. Before AppKit initializes, that process can look terminated.
        _ = NSApplication.shared
        let snapshots = ProcessInfo.processInfo.environment["FNSAY_SNAPSHOTS"] != nil
        if snapshots {
            let setup = AppModel(defaults: preferences, speech: speech, readPermissions: { permissions }, injector: injector)
            try snapshot(ContentView(), model: setup, name: "permission-setup")
        }
        // Migrating onboarding progress must not imply consent to either permission.
        preferences.set(true, forKey: "hasCompletedOnboarding")
        permissions.microphone = .denied
        let model = AppModel(defaults: preferences, speech: speech, readPermissions: { permissions }, injector: injector)
        model.services.selectedASRProvider = .openAICompatible
        model.services.outputMode = .original
        precondition(!model.isOnboarding && !model.permissions.ready && model.headerStatus == "需要授权")
        model.toggleRecording()
        precondition(!model.isBusy && speech.locale.isEmpty)
        permissions.microphone = .authorized
        model.refreshPermissions()
        model.toggleRecording()
        model.insertionTarget = TextInjector.Target(application: .current, name: "示例编辑器")
        speech.state?(.recording)
        await Task.yield()
        model.confirmRecording()
        speech.transcript?("明天上午十点开会。", true)
        await Task.yield()
        precondition(model.insertionFailure == .accessibility && !model.isBusy && !model.canRetry)
        precondition(model.output == "明天上午十点开会。" && attempts.isEmpty && restored == 0 && copies.isEmpty)
        if snapshots {
            model.services = ServiceSettings()
            try snapshot(ContentView(), model: model, name: "permission-result", width: 720, height: 520)
            let panel = RecorderPanelController(model: model)
            try capture(panel.window!.contentView!, name: "overlay-permission")
        }
        model.dismissPanel()
        model.copyOutput()
        precondition(copies == [model.output] && model.status == "已复制" && model.insertionFailure == .accessibility)
        permissions.accessibility = true
        model.refreshPermissions()
        precondition(model.permissions.ready && model.canRetry && attempts.isEmpty && restored == 0)
        if snapshots {
            let panel = RecorderPanelController(model: model)
            try capture(panel.window!.contentView!, name: "overlay-retry")
        }
        model.output = "改到明天下午。"
        for failure in [TextInjector.Failure.targetUnavailable, .paste] {
            result = .failure(failure)
            model.insertOutput()
            precondition(!model.isBusy && model.insertionFailure == failure && model.output == "改到明天下午。")
            precondition(model.insertionHint == failure.reason && model.canRetry)
        }
        result = .success(())
        model.insertOutput()
        precondition(!model.isBusy && model.insertionFailure == nil && model.status == "已发送粘贴指令")
        precondition(attempts == Array(repeating: model.output, count: 3) && restored == 3)
        permissions.accessibility = false
        model.insertOutput()
        precondition(!model.canRetry && model.insertionFailure == .accessibility && attempts.count == 3)
        model.clear()
        precondition(model.insertionFailure == nil && model.insertionTarget == nil && model.output.isEmpty)
        print("Passed: permission guidance, blocked microphone, copy, grant without replay, insertion failures, retry and revocation")
    }

    static func checkWorkers() async throws {
        let python = RuntimeLocator.python(environmentName: ".venv-qwen-mlx")
        precondition(python?.path.contains("/Runtimes/") == true, "Expected bundled runtime")
        let englishURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FNSAY_ENGLISH_AUDIO"]!)
        let tinyOnly = ProcessInfo.processInfo.environment["FNSAY_CHECK_TINYASR"] == "1"
        let audio = tinyOnly ? englishURL.deletingLastPathComponent().appendingPathComponent("mandarin48.wav")
                             : URL(fileURLWithPath: "benchmarks/audio/mandarin.wav")
        precondition(FileManager.default.fileExists(atPath: audio.path))
        var english = ""
        let defaultsOnly = ProcessInfo.processInfo.environment["FNSAY_CHECK_DEFAULTS"] == "1"
        var backends: [LocalASRBackend] = defaultsOnly ? [.cohereFull] : [.mlx06B4bit, .senseVoice]
        if !defaultsOnly && ProcessInfo.processInfo.environment["FNSAY_CHECK_WHISPER"] == "1" {
            backends += [.whisperBase, .whisperEnglish]
        }
        if !defaultsOnly && ProcessInfo.processInfo.environment["FNSAY_CHECK_NEW_ASR"] == "1" {
            backends += [.cohereFull, .cohereNano, .nemotron35, .phonon2]
        }
        if tinyOnly { backends = [.tinyASR] }
        for backend in backends {
            let client = QwenModelClient(backend: backend)
            client.warmUp()
            if backend == .cohereFull {
                let recording = englishURL.deletingLastPathComponent().appendingPathComponent("mandarin48.wav")
                let first: QwenModelClient.Result = try await withCheckedThrowingContinuation { continuation in
                    client.transcribe(audioURL: recording, language: "Chinese") { continuation.resume(with: $0) }
                }
                precondition(first.text.contains("会议") && first.text.contains("设计团队"), first.text)
                precondition(first.prefetch == "skipped" && (first.audioSeconds ?? -1) >= 0)
                precondition(first.audioSeconds! <= first.seconds)
                print("Passed 48 kHz \(backend.name): \(first.seconds)s \(first.text)")
                if ProcessInfo.processInfo.environment["FNSAY_CHECK_IDLE_ASR"] == "1" {
                    try await Task.sleep(nanoseconds: 11_000_000_000)
                    client.setRecording(true)
                    try await Task.sleep(nanoseconds: 6_300_000_000)
                    client.setRecording(false)
                    let afterIdle: QwenModelClient.Result = try await withCheckedThrowingContinuation { continuation in
                        client.transcribe(audioURL: recording, language: "Chinese") { continuation.resume(with: $0) }
                    }
                    precondition(afterIdle.text == first.text)
                    let percent = afterIdle.prefetchPercent ?? -1
                    let elapsed = afterIdle.prefetchSeconds ?? -1
                    precondition((0...100).contains(percent) && elapsed >= 0)
                    precondition(afterIdle.prefetch == (percent == 100 ? "completed" : "partial"))
                    print("Passed bundled recording hints: \(percent)% in \(elapsed)s, ASR \(afterIdle.seconds)s")
                }
                client.setRecording(true)
                client.setRecording(false)
            }
            for language in ["Chinese", nil] where !backend.modelDescriptor.englishOnly {
                let result: QwenModelClient.Result = try await withCheckedThrowingContinuation { continuation in
                    client.transcribe(audioURL: audio, language: language) { continuation.resume(with: $0) }
                }
                if backend == .tinyASR {
                    precondition(result.text.contains("会议") && result.text.contains("设计团队"), result.text)
                    precondition(result.language == "Chinese" && result.audioSeconds != nil)
                } else {
                    precondition(result.text.contains("简单的版本"), "\(backend.name): \(result.text)")
                }
                if backend == .cohereFull, language == "Chinese" {
                    precondition(result.prefetch == "recent")
                    precondition(result.prefetchPercent == nil && result.prefetchSeconds == nil)
                }
                print("Passed \(language ?? "auto") \(backend.name): \(result.seconds)s")
            }
            for language in ["English", nil] {
                let sample: QwenModelClient.Result = try await withCheckedThrowingContinuation { continuation in
                    client.transcribe(audioURL: englishURL, language: language) { continuation.resume(with: $0) }
                }
                precondition(sample.text.lowercased().contains("your name") && sample.text.count < 40, "\(backend.name): \(sample.text)")
                if backend == .tinyASR { precondition(sample.language == "English") }
                print("Passed \(language ?? "auto") \(backend.name): \(sample.text)")
                if defaultsOnly || backend == .senseVoice { english = sample.text }
            }
        }
        if tinyOnly { return }
        var textModels: [LocalTextModel] = [.spokenly]
        if !defaultsOnly { textModels += SparkPrecision.allCases.map(LocalTextModel.spark) }
        for variant in textModels {
            let client = LocalTextModelClient(variant: variant)
            for (locale, source) in [("en-US", english), ("zh-CN", "嗯，我觉得可以先做一个简单的版本。")] {
                let instruction = variant == .spokenly ? "" : PromptDefaults.instruction(PromptDefaults.legacyChinese, locale: locale)
                let result: String = try await withCheckedThrowingContinuation { continuation in
                    client.rewrite(source, instruction: instruction) { continuation.resume(with: $0) }
                }
                precondition(!TextTransforms.changedLanguage(source: source, result: result))
                precondition(result.lowercased().contains(locale == "en-US" ? "your name" : "简单"))
                print("Passed bundled \(variant.name) \(locale): \(result)")
            }
            if variant == .spokenly {
                let correction: String = try await withCheckedThrowingContinuation { continuation in
                    client.rewrite("我们把会议改到周三，不对，周四下午三点半，记得通知产品和设计团队。", instruction: "") {
                        continuation.resume(with: $0)
                    }
                }
                precondition(correction.contains("周四") && !correction.contains("周三"))
                print("Passed bundled Spokenly correction")
                continue
            }
            for mode in [OutputMode.toEnglish, .toChinese] {
                var settings = ServiceSettings()
                settings.outputMode = mode
                let source = mode == .toEnglish ? "你好，请问你的名字是什么？" : english
                let instruction = settings.instruction(for: source, locale: "auto")
                let result: String = try await withCheckedThrowingContinuation { continuation in
                    client.rewrite(source, instruction: instruction) { continuation.resume(with: $0) }
                }
                precondition(TextTransforms.validTranslation(source: source, result: result, mode: mode))
                precondition(result.lowercased().contains(mode == .toEnglish ? "name" : "名"))
                print("Passed bundled \(variant.name) \(mode.name): \(result)")
            }
        }
    }

    @MainActor
    private static func snapshot<Content: View>(_ view: Content, model: AppModel, name: String,
                                                width: CGFloat = 820, height: CGFloat = 620) throws {
        let root = view.environmentObject(model).environmentObject(model.models).frame(width: width, height: height)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        try capture(host, name: name)
    }

    @MainActor
    private static func capture(_ host: NSView, name: String) throws {
        host.layoutSubtreeIfNeeded()
        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/checks/\(name).png"))
    }
}
