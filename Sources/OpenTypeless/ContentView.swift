import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var onboardingModelManager = LocalModelManager()
    private let canvas = Color(red: 0.965, green: 0.966, blue: 0.958)
    private let ink = Color(red: 0.08, green: 0.085, blue: 0.075)
    private let accent = Color(red: 0.24, green: 0.37, blue: 0.34)

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.isOnboarding {
                onboarding
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        intro
                        dictationCard
                        if !model.transcript.isEmpty || !model.output.isEmpty { resultCard }
                        else { quietHint }
                    }
                    .frame(maxWidth: 700, alignment: .leading)
                    .padding(.horizontal, 44)
                    .padding(.vertical, 34)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
        .background(canvas)
        .foregroundStyle(ink)
    }

    private var onboarding: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 24)
            switch model.onboardingStep {
            case .introduction:
                onboardingSetup
            case .recording:
                onboardingWaveform
                VStack(spacing: 9) {
                    Text("正在聆听")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("读完后再按一下 Fn")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                phraseCard
            case .processing:
                ProgressView().controlSize(.large).scaleEffect(1.15)
                VStack(spacing: 9) {
                    Text("首次初始化中")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(model.textProcessingEnabled ? "Qwen 正在转写，Spark 正在整理。首次会稍久一些。" : "Qwen 正在转写。首次会稍久一些。")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            case .complete:
                onboardingSymbol("checkmark", fill: accent)
                VStack(spacing: 9) {
                    Text("准备好了")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("以后按一下 Fn 开始，再按一下结束，结果会自动粘贴。")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                if !model.output.isEmpty {
                    Text(model.output)
                        .font(.system(size: 14)).lineSpacing(4)
                        .padding(18).frame(maxWidth: 520, alignment: .leading)
                        .background(accent.opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                Button("开始使用") { model.finishOnboarding() }
                    .buttonStyle(.borderedProminent).tint(ink).controlSize(.large)
            }
            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .onAppear { onboardingModelManager.refresh() }
    }

    private var onboardingSetup: some View {
        VStack(spacing: 18) {
            onboardingSymbol("waveform", fill: accent)
            VStack(spacing: 8) {
                Text("开始前先准备模型")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("完成下载后，说一句话试试效果。")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("下载来源").font(.system(size: 12, weight: .medium))
                        Text(onboardingModelManager.downloadSource.detail)
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("下载来源", selection: $onboardingModelManager.downloadSource) {
                        ForEach(ModelDownloadSource.allCases) { source in
                            Text(source.name).tag(source)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                Text("自动选择会在下载前测试两个站点的响应延迟，选择更快的来源。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Divider()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("语音模型 · 必需").font(.system(size: 13, weight: .medium))
                        Text("先选择版本，再下载对应模型").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.selectedASRProvider == .localQwen {
                        Picker("语音模型", selection: $model.selectedASRBackend) {
                            ForEach(QwenASRBackend.allCases) { backend in
                                Text(backend.name).tag(backend)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 190)
                    }
                }
                onboardingModelRow(
                    title: "当前选择",
                    descriptor: model.selectedASRProvider == .localQwen ? model.selectedASRBackend.modelDescriptor : nil
                )
                Toggle(isOn: $model.textProcessingEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("启用口述整理").font(.system(size: 13, weight: .medium))
                        Text("整理口头禅、重复表达和停顿；关闭则直接粘贴转写结果。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                if model.textProcessingEnabled {
                    onboardingModelRow(title: "文本整理 · 必需", descriptor: .spark)
                }
            }
            .padding(16)
            .frame(maxWidth: 520)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.07)))
            let ready = onboardingModelsReady
            Button {
                model.toggleRecording()
            } label: {
                Label("开始语音测试", systemImage: ready ? "mic.fill" : "lock.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(ink)
            .controlSize(.large)
            .disabled(!ready)
            Text(ready ? "按一下 Fn 也可以开始" : "请先下载必需模型")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var onboardingModelsReady: Bool {
        let asrReady = model.selectedASRProvider != .localQwen
            || LocalModelManager.isDownloaded(model.selectedASRBackend.modelDescriptor)
        let llmReady = !model.textProcessingEnabled
            || model.selectedTextProcessor != .localSpark
            || LocalModelManager.isDownloaded(.spark)
        return asrReady && llmReady
    }

    @ViewBuilder
    private func onboardingModelRow(title: String, descriptor: LocalModelDescriptor?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: descriptor == .spark ? "wand.and.stars" : "waveform")
                .foregroundStyle(accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                if let descriptor { Text(descriptor.displayName).font(.system(size: 10)).foregroundStyle(.secondary) }
                else { Text("当前使用外部 ASR，无需下载本地模型").font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            Spacer()
            if let descriptor {
                onboardingDownloadStatus(descriptor)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder
    private func onboardingDownloadStatus(_ descriptor: LocalModelDescriptor) -> some View {
        switch onboardingModelManager.state(for: descriptor) {
        case .downloaded:
            Label("已准备", systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(.green)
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
                .buttonStyle(.borderedProminent).controlSize(.small).tint(ink)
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
        Text("“\(AppModel.onboardingPhrase)”")
            .font(.system(size: 15, weight: .medium).italic())
            .frame(maxWidth: 520)
            .padding(.horizontal, 22).padding(.vertical, 18)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.07)))
    }

    private func onboardingSymbol(_ name: String, fill: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 34, weight: .bold))
            .frame(width: 76, height: 76)
            .background(fill.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var onboardingWaveform: some View {
        TimelineView(.animation(minimumInterval: 0.08)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { index in
                    Capsule().fill(accent)
                        .frame(width: 6, height: 14 + abs(sin(time * 5.2 + Double(index))) * 42)
                }
            }.frame(width: 110, height: 70)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform").font(.system(size: 16, weight: .bold))
            Text("Open Typeless").font(.system(size: 14, weight: .bold))
            Spacer()
            Circle().fill(model.isRecording ? .red : accent).frame(width: 7, height: 7)
            Text(model.status).font(.system(size: 11)).foregroundStyle(.secondary)
            Button {
                SettingsWindowController.show(model: model)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("打开设置")
        }
        .padding(.horizontal, 28)
        .frame(height: 58)
        .background(.white.opacity(0.78))
        .overlay(alignment: .bottom) { Divider().opacity(0.45) }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("说话，不要打字")
                .font(.system(size: 36, weight: .bold, design: .rounded)).tracking(-1.2)
            Text("按一下 Fn 开始口述，再按一下结束；整理完成后自动粘贴。")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    private var dictationCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42).background(accent.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("口述").font(.system(size: 15, weight: .bold))
                    Text(model.pipelineLabel).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                keyCap("Fn")
            }.padding(20)
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "mic.fill").font(.system(size: 12, weight: .bold))
                Text(model.isRecording ? "再按一下 Fn 结束" : "点击开始，或按一下 Fn")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Picker("语言", selection: $model.selectedLanguage) {
                    ForEach(AppModel.languages) { language in Text(language.name).tag(language) }
                }.labelsHidden().frame(width: 120)
                Button(model.isRecording ? "完成" : "开始口述") { model.toggleRecording() }
                    .buttonStyle(.borderedProminent).tint(ink).controlSize(.small)
            }.padding(16)
        }
        .background(.white).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.black.opacity(0.07)))
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("这次口述").font(.system(size: 15, weight: .bold))
                Spacer()
                Button { model.clear() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            textBlock(title: "原始转写", text: $model.transcript, fill: canvas)
            textBlock(title: "整理后的文字", text: $model.output, fill: accent.opacity(0.08))
            HStack(spacing: 9) {
                Button { model.copyOutput() } label: { Label("复制", systemImage: "doc.on.doc") }.buttonStyle(.bordered)
                Button { model.insertOutput() } label: { Label("插入当前应用", systemImage: "arrow.down.to.line") }
                    .buttonStyle(.borderedProminent).tint(ink)
            }
        }
        .padding(20).background(.white).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.black.opacity(0.07)))
    }

    private var quietHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(.secondary)
            Text("录音和文本整理都在本机完成。确认前只写入临时音频文件。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(.horizontal, 2)
    }

    private func keyCap(_ value: String) -> some View {
        Text(value).font(.system(size: 11, weight: .bold)).padding(.horizontal, 9).frame(height: 27)
            .background(canvas).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.black.opacity(0.14)))
    }

    private func textBlock(title: String, text: Binding<String>, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            TextEditor(text: text).scrollContentBackground(.hidden).font(.system(size: 13)).frame(minHeight: 70)
        }.padding(13).background(fill).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
