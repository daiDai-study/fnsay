import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var onboardingModelManager: LocalModelManager
    @State private var showOriginal = false
    @State private var showTiming = false
    @State private var browseNewModels: Bool?
    private let accent = VoiceStyle.accent
    private let detail = VoiceStyle.detail

    var body: some View {
        VStack(spacing: 0) {
            header
            if !model.permissions.ready || (model.isOnboarding && model.onboardingStep == .introduction) {
                DictationPermissionGuide()
            }
            if model.isOnboarding {
                GeometryReader { proxy in
                    ScrollView { onboarding.frame(minHeight: proxy.size.height) }
                }
            } else {
                GeometryReader { proxy in
                    ScrollView {
                        let compact = proxy.size.height < 510
                        VStack(spacing: compact ? 16 : 24) {
                            if model.transcript.isEmpty {
                                recorder(compact: compact)
                            } else {
                                resultCard
                            }
                            if let missing = model.missingModel, !model.isBusy {
                                onboardingModelRow(title: "使用前需要下载", descriptor: missing)
                                    .padding(16).voiceSurface()
                            }
                            if model.services.speechModel != nil {
                                modelChoices.disabled(model.isBusy)
                            }
                            quietHint
                        }
                        .frame(maxWidth: 700, minHeight: proxy.size.height - 34)
                        .padding(.horizontal, 34)
                        .padding(.top, 8).padding(.bottom, 26)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .background { VoiceStyle.backdrop }
        .disabled(onboardingModelManager.managingStorage)
        .foregroundStyle(VoiceStyle.ink)
        .tint(accent)
        .preferredColorScheme(.light)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
        .onChange(of: model.services) { _ in if model.isOnboarding { model.prepareModels() } }
        .onChange(of: model.services.selectedASRBackend) { _ in browseNewModels = nil }
        .onChange(of: model.stage) { if $0 == .requesting { showOriginal = false } }
    }

    private var onboarding: some View {
        VStack(spacing: 18) {
            switch model.onboardingStep {
            case .introduction:
                onboardingSetup
            case .recording:
                recorder(compact: true)
                phraseCard
            case .processing:
                recorder(compact: true)
                if model.stage == .shaping {
                    Button("使用原文") { model.useTranscript() }.buttonStyle(VoiceButtonStyle())
                }
                Text("首次加载模型可能需要几秒钟。").foregroundStyle(detail)
            case .complete:
                onboardingSymbol("checkmark", fill: VoiceStyle.mint)
                VStack(spacing: 9) {
                    Text(model.cleanupNotice == nil ? "语音测试完成" : "请检查测试结果")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(recordingHint)
                        .font(.system(size: 13)).foregroundStyle(detail)
                }
                if let notice = model.cleanupNotice {
                    Text(notice).foregroundStyle(VoiceStyle.amber)
                }
                if !model.output.isEmpty {
                    Text(model.output)
                        .font(.system(size: 14)).lineSpacing(4)
                        .padding(18).frame(maxWidth: 520, alignment: .leading)
                        .voiceSurface()
                }
                Text(model.timing).font(.callout).foregroundStyle(detail)
                Button("开始使用") { model.finishOnboarding() }
                    .buttonStyle(VoiceButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40).padding(.vertical, 16)
        .onAppear { onboardingModelManager.refresh() }
    }

    private var onboardingSetup: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Button { model.toggleRecording() } label: { onboardingSymbol("mic.fill", fill: accent) }
                    .buttonStyle(.plain).accessibilityLabel("开始语音测试")
                    .disabled(model.missingModel != nil || model.isBusy || model.permissions.microphoneBlocked)
                Text("试试你的第一句口述")
                    .font(.system(size: 25, weight: .bold))
                privacyLabel
            }
            VStack(alignment: .leading, spacing: 12) {
                if model.services.speechModel != nil || model.services.localTextModel != nil {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("下载来源").font(.system(size: 13, weight: .medium))
                            Text(onboardingModelManager.downloadSource.detail)
                                .font(.system(size: 11)).foregroundStyle(detail)
                        }
                        Spacer()
                        VoiceMenu(title: "下载来源", options: ModelDownloadSource.allCases,
                                  selection: $onboardingModelManager.downloadSource, name: \.name)
                    }
                    Divider()
                }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("语音模型 · 必需").font(.system(size: 13, weight: .medium))
                        Text(model.services.speechModel == nil ? "外部 API" : model.services.selectedASRBackend.recommendation)
                            .font(.system(size: 11)).foregroundStyle(detail)
                    }
                    Spacer()
                    if model.services.selectedASRProvider == .local {
                        VoiceMenu(title: "语音模型", options: LocalASRBackend.allCases,
                                  selection: $model.services.selectedASRBackend, name: \.menuTitle)
                    }
                }
                if let speechModel = model.services.speechModel {
                    HStack {
                        Label(speechModel == .tinyASR ? "本地模型 · Hugging Face" : "本地模型", systemImage: "internaldrive")
                            .font(.system(size: 12)).foregroundStyle(detail)
                        Spacer()
                        onboardingDownloadStatus(speechModel)
                    }
                }
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("口述语言").font(.system(size: 13, weight: .medium))
                        Text(languageHint).font(.system(size: 11)).foregroundStyle(detail)
                    }
                    Spacer()
                    languagePicker
                }
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("输出方式").font(.system(size: 13, weight: .medium))
                        Text(model.services.outputMode.detail)
                            .font(.system(size: 11)).foregroundStyle(detail)
                    }
                    Spacer()
                    outputPicker
                }
                if let descriptor = model.services.localTextModel?.descriptor {
                    onboardingModelRow(title: descriptor == .spokenly ? "整理 · 约 645 MB · Hugging Face" : "\(model.services.outputMode.name) · 必需", descriptor: descriptor)
                }
            }
            .padding(20)
            .disabled(model.isBusy)
            .frame(maxWidth: 550)
            .voiceSurface()
            let ready = model.missingModel == nil
            HStack(spacing: 14) {
                Button {
                    model.toggleRecording()
                } label: {
                    Label(model.isBusy ? model.actionTitle : "开始语音测试", systemImage: ready ? "mic.fill" : "lock.fill")
                }
                .buttonStyle(VoiceButtonStyle())
                .disabled(!ready || model.isBusy || model.permissions.microphoneBlocked)
                if model.isBusy {
                    cancelButton
                } else {
                    Text(!ready ? "请先下载必需模型" : model.shortcutAvailable ? "也可以按 Fn 开始" : "测试结果会显示在这里")
                        .font(.system(size: 12)).foregroundStyle(detail)
                }
            }
        }
    }

    private func onboardingModelRow(title: String, descriptor: LocalModelDescriptor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: descriptor.isTextModel ? "wand.and.stars" : "waveform")
                .foregroundStyle(accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(descriptor.displayName).font(.system(size: 11)).foregroundStyle(detail)
            }
            Spacer()
            onboardingDownloadStatus(descriptor)
        }
    }

    @ViewBuilder
    private func onboardingDownloadStatus(_ descriptor: LocalModelDescriptor) -> some View {
        switch onboardingModelManager.state(for: descriptor) {
        case .downloaded:
            Label("已就绪", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(VoiceStyle.mint)
        case .downloading:
            let isPaused = onboardingModelManager.pausedModels.contains(descriptor)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    if isPaused {
                        Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
                        Text("已暂停").font(.system(size: 10)).foregroundStyle(.secondary)
                    } else if let progress = onboardingModelManager.downloadProgress[descriptor] {
                            ProgressView(value: progress).frame(width: 76)
                            Text("\(Int(progress * 100))%").font(.system(size: 10, design: .monospaced))
                    } else {
                        ProgressView().controlSize(.small)
                        Text("正在连接…").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                let bytes = onboardingModelManager.downloadBytes[descriptor] ?? 0
                let speed = isPaused ? 0 : (onboardingModelManager.downloadSpeed[descriptor] ?? 0)
                Text(bytes > 0
                     ? "已接收 \(formatBytes(bytes)) · \(formatBytes(Int64(speed)))/s"
                     : "等待下载数据…")
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                if let detail = onboardingModelManager.sourceSelectionDetails[descriptor] {
                    Text(detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Button {
                        onboardingModelManager.togglePause(descriptor)
                    } label: {
                        Label(isPaused ? "继续" : "暂停", systemImage: isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                    Button {
                        onboardingModelManager.cancel(descriptor)
                    } label: {
                        Label("取消", systemImage: "xmark")
                    }
                    .buttonStyle(.borderless).controlSize(.mini)
                }
            }
        case .notDownloaded:
            Button("下载") { onboardingModelManager.download(descriptor) }
                .buttonStyle(VoiceButtonStyle(compact: true))
        case .failed(let message):
            VStack(alignment: .trailing, spacing: 3) {
                Button("重试") { onboardingModelManager.download(descriptor) }
                    .buttonStyle(.bordered).controlSize(.small)
                Text(message).font(.system(size: 9)).foregroundStyle(.red).lineLimit(1)
            }
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        if value >= 1_024 { return String(format: "%.1f KB", value / 1_024) }
        return "\(bytes) B"
    }

    private var phraseCard: some View {
        Text("“\(model.onboardingPhrase)”")
            .font(.system(size: 15, weight: .medium).italic())
            .frame(maxWidth: 520)
            .padding(.horizontal, 22).padding(.vertical, 18)
            .voiceSurface()
    }

    private func onboardingSymbol(_ name: String, fill: Color) -> some View {
        ZStack {
            VoiceRibbon().frame(width: 420, height: 76)
            Image(systemName: name)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white).frame(width: 58, height: 58)
                .background(fill.gradient, in: Circle())
                .shadow(color: fill.opacity(0.25), radius: 8, y: 4)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform").font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white).frame(width: 32, height: 32)
                .background(VoiceStyle.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text("FnSay").font(.system(size: 17, weight: .bold, design: .rounded)).fixedSize()
            Spacer()
            let warning = !model.permissions.ready || !model.shortcutAvailable || model.missingModel != nil
                || model.insertionFailure != nil || model.translationFailed
            let statusColor = model.isRecording ? VoiceStyle.coral : warning ? VoiceStyle.amber : VoiceStyle.mint
            Circle().fill(statusColor).frame(width: 7, height: 7)
                .padding(4).background(statusColor.opacity(0.12), in: Circle())
            Text(model.headerStatus)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(detail).lineLimit(2).help(model.headerStatus)
            Button {
                SettingsWindowController.show(model: model)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium)).frame(width: 36, height: 36)
                    .background(.white, in: Circle()).overlay(Circle().strokeBorder(VoiceStyle.hairline))
            }
            .buttonStyle(.plain).foregroundStyle(VoiceStyle.ink)
            .help("打开设置").accessibilityLabel("打开设置")
        }
        .padding(.leading, 85).padding(.trailing, 28)
        .frame(height: 64)
    }

    private var languageHint: String {
        if model.services.speechModel == .tinyASR { return "每次识别一种语言" }
        return model.availableLanguages.count == 1 ? "当前模型仅支持英文" : "你说的语言"
    }

    private var languagePicker: some View {
        VoiceSegments(options: model.availableLanguages, selection: $model.selectedLanguage, title: \.name)
            .frame(width: CGFloat(model.availableLanguages.count) * 76)
            .accessibilityLabel("口述语言")
            .help(model.services.speechModel == .tinyASR
                  ? "自动识别会为整段录音选择中文或英文，短句建议手动选择。"
                  : "只影响下次识别。中英混说建议选自动识别，翻译请在输出方式中选择。")
            .disabled(model.isBusy)
    }

    private var outputSelection: Binding<OutputMode> {
        Binding(
            get: { model.services.outputMode },
            set: { value in
                var services = model.services
                services.outputMode = value
                if model.isOnboarding { model.services = services }
                else { model.applySettings(services) }
            }
        )
    }

    private var outputPicker: some View {
        VoiceMenu(title: "输出方式", options: OutputMode.allCases, selection: outputSelection, name: \.name)
        .disabled(model.isBusy)
        .help("原文和整理保留口述语言。只有选择译成中文或英文时才翻译。")
    }

    private var languageControls: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                controlHeading("口述语言", hint: model.availableLanguages.count == 1 || model.services.speechModel == .tinyASR
                               ? languageHint : "中英混说选自动识别")
                if model.availableLanguages.count == 1 {
                    Label("English", systemImage: "lock.fill")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                        .frame(width: 228, height: 38).background(.white, in: Capsule())
                        .overlay(Capsule().strokeBorder(VoiceStyle.hairline))
                } else {
                    languagePicker
                }
            }
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(detail).frame(height: 38)
            VStack(alignment: .leading, spacing: 7) {
                controlHeading("输出方式", hint: model.services.outputMode.detail)
                VoiceSegments(options: OutputMode.allCases, selection: outputSelection, title: \.name)
                    .frame(width: 310).accessibilityLabel("输出方式")
            }
        }
        .disabled(model.isBusy)
    }

    private func controlHeading(_ title: String, hint: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(hint).font(.system(size: 11)).foregroundStyle(detail)
        }.padding(.leading, 6)
    }

    private var nextDictationControls: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("下次口述语言")
                    .font(.system(size: 13, weight: .semibold))
                Text(languageHint).font(.system(size: 11)).foregroundStyle(detail)
            }
            languagePicker
            Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(detail)
            VStack(alignment: .leading, spacing: 2) {
                Text("下次输出")
                    .font(.system(size: 13, weight: .semibold))
                Text(model.services.outputMode.detail).font(.system(size: 11)).foregroundStyle(detail)
            }
            outputPicker
        }
    }

    private var recordingHint: String {
        if model.permissions.microphoneBlocked { return "请先开启麦克风，再开始口述。" }
        if !model.permissions.accessibility { return "可以在这里口述，再复制文字到其他应用。" }
        if !model.shortcutAvailable { return "Fn 暂不可用，请点击麦克风开始口述。" }
        return "在这里口述可编辑文字。在其他应用按 Fn 开始，再按一次自动粘贴。"
    }

    private func recorder(compact: Bool) -> some View {
        let needsDownload = model.missingModel != nil && !model.isBusy
        return VStack(spacing: compact ? 9 : 15) {
            Button {
                model.toggleRecording()
            } label: {
                VStack(spacing: compact ? 1 : 5) {
                    microphone(size: compact ? 82 : 104, locked: needsDownload)
                        .padding(25)
                        .background {
                            VoiceRibbon(live: model.isRecording)
                                .frame(width: compact ? 645 : 720, height: compact ? 162 : 220)
                        }
                    HStack(spacing: 10) {
                        Text(needsDownload ? "先下载模型" : model.actionTitle)
                            .font(.system(size: compact ? 22 : 26, weight: .bold))
                        if !needsDownload && model.shortcutAvailable && (!model.isBusy || model.isRecording) { keyCap("Fn") }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(VoiceActionStyle())
            .disabled(needsDownload || (model.isBusy ? !model.isRecording : model.permissions.microphoneBlocked))
            .accessibilityLabel(needsDownload ? "先下载模型" : model.actionTitle)
            if needsDownload {
                languageControls
            } else {
                ZStack {
                    VStack(spacing: compact ? 9 : 15) {
                        Text(recordingHint)
                            .font(.system(size: 13)).foregroundStyle(detail)
                        languageControls
                    }
                    .opacity(model.isBusy ? 0 : 1)
                    .accessibilityHidden(model.isBusy)
                    if model.isBusy {
                        VStack(spacing: 8) {
                            if model.isRecording {
                                Text(model.recordingSince, style: .timer)
                                    .font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(VoiceStyle.coral)
                            }
                            if model.stage != .inserting { cancelButton }
                        }
                    }
                }
            }
        }
    }

    private func microphone(size: CGFloat, locked: Bool = false) -> some View {
        let tone = model.isRecording ? VoiceStyle.coral : accent
        return ZStack {
            Circle().fill(tone.opacity(0.07)).padding(-23)
            Circle().strokeBorder(tone.opacity(0.15)).padding(-23)
            Circle().fill(.white.opacity(0.9)).padding(-10)
            Circle().fill(model.isRecording ? VoiceStyle.live : VoiceStyle.primary)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2))
                .shadow(color: tone.opacity(0.30), radius: 11, y: 6)
            if model.isBusy && !model.isRecording {
                ProgressView().environment(\.colorScheme, .dark)
            } else {
                Image(systemName: locked ? "arrow.down.to.line" : model.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: size * 0.43, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }

    private var cancelButton: some View {
        Button("取消") { model.cancelRecording() }
            .buttonStyle(VoiceButtonStyle(prominent: false, compact: true))
    }

    private var resultControls: some View {
        HStack {
            if model.stage == .shaping {
                cancelButton
                Spacer()
                Button("使用原文") { model.useTranscript() }.buttonStyle(VoiceButtonStyle())
            } else {
                nextDictationControls
                Spacer()
                Button {
                    model.toggleRecording()
                } label: {
                    Label("新口述", systemImage: "mic.fill")
                }
                .buttonStyle(VoiceButtonStyle()).disabled(model.isBusy || model.missingModel != nil || model.permissions.microphoneBlocked)
            }
        }
    }

    private var showNewModels: Bool {
        browseNewModels ?? [.cohereFull, .cohereNano, .nemotron35, .phonon2, .tinyASR].contains(model.services.selectedASRBackend)
    }

    private var modelChoices: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("识别模型").font(.system(size: 15, weight: .bold))
                VoiceMenu(title: "切换语音识别模型", options: LocalASRBackend.allCases, selection: Binding(
                    get: { model.services.selectedASRBackend },
                    set: { selectBackend($0) }
                ), name: \.menuTitle)
                Spacer()
                VoiceSegments(options: [false, true], selection: Binding(
                    get: { showNewModels }, set: { browseNewModels = $0 }
                )) { $0 ? "新模型" : "常用" }
                .frame(width: 152).accessibilityLabel("浏览模型分组")
            }
            HStack(spacing: showNewModels ? 10 : 14) {
                if showNewModels {
                    choice(.cohereFull, title: "Cohere 2", detail: "完整版", icon: "text.quote", color: accent, size: "2.57 GB")
                    choice(.cohereNano, title: "Cohere 2", detail: "Nano", icon: "bolt.fill", color: VoiceStyle.mint, size: "568 MB")
                    choice(.nemotron35, title: "Nemotron", detail: "3.5 · 0.6B", icon: "waveform", color: VoiceStyle.mint, size: "756 MB")
                    choice(.phonon2, title: "Phonon-2", detail: "Parakeet", icon: "character.bubble", color: VoiceStyle.amber, size: "350 MB")
                    choice(.tinyASR, title: "TinyASR", detail: "轻量 · INT4", icon: "waveform", color: accent, size: "76 MB")
                } else {
                    choice(.senseVoice, title: "极速", detail: "日常短句", icon: "bolt.fill", color: VoiceStyle.amber)
                    choice(.mlx06B4bit, title: "均衡", detail: "中英混说", icon: "waveform", color: accent)
                    choice(.mlx8bit, title: "精细", detail: "长句与专业术语", icon: "scope", color: VoiceStyle.mint)
                }
            }
        }
    }

    private func selectBackend(_ backend: LocalASRBackend) {
        guard model.services.selectedASRBackend != backend else { return }
        var settings = model.services
        settings.selectedASRBackend = backend
        model.applySettings(settings)
    }

    private func choice(_ backend: LocalASRBackend, title: String, detail: String, icon: String, color: Color, size: String? = nil) -> some View {
        let active = model.services.selectedASRBackend == backend
        let installed = onboardingModelManager.state(for: backend.modelDescriptor) == .downloaded
        let compact = showNewModels
        let iconSize: CGFloat = compact ? 24 : 36
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let status = Group {
            if active {
                Image(systemName: "checkmark.circle.fill").font(.system(size: compact ? 15 : 18)).foregroundStyle(accent)
            } else if !installed {
                Image(systemName: "arrow.down.circle").font(.system(size: compact ? 14 : 16)).foregroundStyle(VoiceStyle.detail)
            }
        }
        return Button {
            selectBackend(backend)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: compact ? 6 : 10) {
                    Image(systemName: icon).font(.system(size: compact ? 14 : 17, weight: .bold)).foregroundStyle(color)
                        .frame(width: iconSize, height: iconSize)
                        .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: compact ? 14 : 15, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.9)
                        Text(detail).font(.system(size: 12)).foregroundStyle(VoiceStyle.detail)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                    if !compact { status }
                }
                HStack(spacing: 2) {
                    Text(size.map { "\(backend.modelDescriptor.languageSupport) · \($0)" } ?? backend.modelDescriptor.variant)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.9)
                        .foregroundStyle(active ? accent : VoiceStyle.detail)
                    if compact {
                        Spacer(minLength: 0)
                        status
                    }
                }
                .frame(minHeight: compact ? 16 : nil)
            }
            .padding(.horizontal, compact ? 9 : 16).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? VoiceStyle.lilac : Color.white, in: shape)
            .overlay(shape.strokeBorder(active ? accent : VoiceStyle.hairline, lineWidth: active ? 1.6 : 1))
            .shadow(color: accent.opacity(active ? 0.10 : 0.04), radius: 8, y: 4)
        }
        .buttonStyle(VoiceActionStyle()).help(installed ? backend.recommendation : "\(backend.recommendation) · 需下载")
        .accessibilityLabel(backend.menuTitle)
        .accessibilityValue(installed ? "已下载" : "待下载")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var resultCard: some View {
        VStack(spacing: 16) {
            resultControls
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "text.alignleft").foregroundStyle(accent)
                    Text(model.stage == .shaping ? "原始转写" : "本次口述").font(.system(size: 16, weight: .bold))
                    if let language = model.dictationLanguage {
                        Text("\(language.name) → \(model.resultMode?.name ?? "原文")")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                    }
                    if let breakdown = model.timingDetail, !model.timing.isEmpty {
                        Button { showTiming.toggle() } label: {
                            HStack(spacing: 4) {
                                Text(model.timing).monospacedDigit()
                                Image(systemName: "info.circle").foregroundStyle(accent)
                            }
                            .font(.system(size: 12)).foregroundStyle(detail)
                        }
                        .buttonStyle(.plain).help("查看录音长度与转写耗时")
                        .popover(isPresented: $showTiming) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("转写耗时明细").font(.headline)
                                Text(breakdown).monospacedDigit().lineSpacing(5).textSelection(.enabled)
                            }
                            .padding(16)
                        }
                    } else {
                        Text(model.timing).font(.system(size: 12)).monospacedDigit().foregroundStyle(detail)
                    }
                    Spacer()
                    if model.stage == .shaping {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { model.clear() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }
                            .buttonStyle(.plain).foregroundStyle(detail).help("清空本次结果")
                            .accessibilityLabel("清空本次结果").disabled(model.isBusy)
                    }
                }
                if model.stage == .shaping {
                    Text(model.transcript).font(.system(size: 16)).textSelection(.enabled)
                } else {
                    if let reason = model.insertionHint {
                        Label("未插入到 \(model.targetName) · \(reason)", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(VoiceStyle.amber)
                    }
                    if let notice = model.cleanupNotice {
                        Label(notice, systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(VoiceStyle.amber)
                    }
                    TextEditor(text: $model.output)
                        .scrollContentBackground(.hidden).font(.system(size: 16)).lineSpacing(4)
                        .frame(minHeight: 80).padding(12)
                        .background(VoiceStyle.lilac.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("编辑口述结果")
                    HStack(spacing: 10) {
                        if model.transcript != model.output {
                            Button {
                                showOriginal.toggle()
                            } label: {
                                Label(showOriginal ? "收起原文" : "查看原始转写", systemImage: showOriginal ? "chevron.up" : "chevron.down")
                            }
                            .buttonStyle(.plain).foregroundStyle(accent)
                        } else {
                            Label("可直接编辑", systemImage: "pencil").foregroundStyle(detail)
                        }
                        Spacer()
                        if model.insertionTarget != nil && model.permissions.accessibility {
                            Button(model.insertionFailure == nil ? "再次插入到 \(model.targetName)" : "重试插入到 \(model.targetName)") {
                                model.insertOutput()
                            }
                                .buttonStyle(VoiceButtonStyle(prominent: false, compact: true))
                                .lineLimit(1).disabled(!model.canRetry)
                        }
                        Button { model.copyOutput() } label: { Label("复制", systemImage: "doc.on.doc") }
                            .buttonStyle(VoiceButtonStyle(compact: true))
                            .disabled(model.output.isEmpty || model.isBusy)
                    }
                    if showOriginal && model.transcript != model.output {
                        Text(model.transcript).textSelection(.enabled).foregroundStyle(detail)
                    }
                }
            }
            .padding(20).voiceSurface()
        }
    }

    private var quietHint: some View {
        VStack(spacing: 6) {
            if model.services.outputMode != .original || model.services.speechModel == nil {
                Text(model.services.pipelineLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(detail)
            }
            privacyLabel
        }
    }

    private var privacyLabel: some View {
        let local = model.services.isLocalOnly
        return Label(model.services.privacyLabel, systemImage: local ? "lock.shield.fill" : "network")
            .font(.system(size: 12)).foregroundStyle(local ? detail : VoiceStyle.amber)
    }

    private func keyCap(_ value: String) -> some View {
        Text(value).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(accent)
            .padding(.horizontal, 9).frame(height: 25)
            .background(.white, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(accent.opacity(0.23)))
            .shadow(color: accent.opacity(0.15), radius: 1, y: 2)
    }

}
