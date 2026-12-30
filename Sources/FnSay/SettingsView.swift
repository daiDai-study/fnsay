import AppKit
import SwiftUI

struct SettingsView: View {
    enum SettingsPage: Hashable {
        case services
        case models
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var modelManager: LocalModelManager
    @State private var draft = ServiceSettings()
    @State private var removal: ModelStorage.Request?
    @State private var saved = false
    @State private var page: SettingsPage
    @FocusState private var focusedField: String?

    private let textBackground = VoiceStyle.lilac.opacity(0.46)
    private let accent = VoiceStyle.accent
    private let detail = VoiceStyle.detail
    private var inUse: Set<LocalModelDescriptor> { Set(model.services.requiredModels) }
    private var storageLocked: Bool { model.isBusy || modelManager.scanningStorage || modelManager.managingStorage }

    init(page: SettingsPage = .services) {
        _page = State(initialValue: page)
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if page == .services {
                        serviceSettings.disabled(model.isBusy)
                    } else {
                        modelCatalogSection
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.top, 10).padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .id(page)
            footer.padding(.horizontal, 30).padding(.vertical, 18)
                .background(.white.opacity(0.82))
                .overlay(alignment: .top) { Rectangle().fill(VoiceStyle.hairline).frame(height: 1) }
        }
        .background { VoiceStyle.backdrop }
        .foregroundStyle(VoiceStyle.ink).tint(accent)
        .preferredColorScheme(.light)
        .frame(minWidth: 620, idealWidth: 680, minHeight: 550, idealHeight: 620)
        .onAppear { modelManager.refresh(); draft = model.services }
        .onChange(of: model.services) { draft = $0 }
        .onChange(of: draft) { _ in saved = false }
        .disabled(modelManager.managingStorage)
        .alert(removal?.title ?? "", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal) { request in
            Button("取消", role: .cancel) {}
            Button(request.button, role: .destructive) {
                Task {
                    guard !model.isBusy else { return }
                    await modelManager.perform(request, inUse: inUse)
                }
            }
        } message: { request in
            Text(request.message)
        }
    }

    @ViewBuilder
    private var serviceSettings: some View {
        HStack {
            stageHeader(icon: "waveform", title: "语音识别", subtitle: "识别你说的语言，不做翻译")
            Spacer()
            Button("使用推荐组合") { draft.useRecommendedCombination() }
                .buttonStyle(.borderless).foregroundStyle(accent)
                .help("选择 Cohere Transcribe 2 完整版 + Spokenly 整理，保存后生效")
        }
        asrSection
        stageHeader(icon: "wand.and.stars", title: "文字输出", subtitle: "原文和整理都保留口述语言")
            .padding(.top, 10)
        processingSection
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.isBusy ? "口述结束后可修改设置" : draft.pipelineLabel).font(.system(size: 12, weight: .semibold))
                Text(draft.privacyLabel).font(.system(size: 12))
                    .foregroundStyle(draft.isLocalOnly ? detail : VoiceStyle.amber)
            }
            Spacer()
            Button {
                model.applySettings(draft)
                saved = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { saved = false }
            } label: {
                Label(saved ? "已保存" : "保存设置", systemImage: saved ? "checkmark" : "square.and.arrow.down")
            }
            .buttonStyle(VoiceButtonStyle())
            .disabled(model.isBusy || (!saved && draft == model.services))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.top, 2)
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(VoiceStyle.primary, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            Text("口述设置").font(.system(size: 21, weight: .bold))
            Spacer()
            VoiceSegments(options: [.services, .models], selection: $page) { $0 == .services ? "服务" : "模型管理" }
                .frame(width: 206).accessibilityLabel("设置页面")
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 22)
    }

    private var asrSection: some View {
        settingsPanel {
            pickerRow(title: "识别服务", subtitle: "选择本地模型或外部 API") {
                VoiceSegments(options: ASRProviderKind.allCases, selection: $draft.selectedASRProvider, title: \.name)
                    .frame(width: 206).accessibilityLabel("识别服务")
            }
            if draft.selectedASRProvider == .local {
                Divider()
                pickerRow(title: "本地模型", subtitle: draft.selectedASRBackend.recommendation) {
                    VoiceMenu(title: "本地模型", options: LocalASRBackend.allCases,
                              selection: $draft.selectedASRBackend) { backend in
                        modelOptionName(backend.menuTitle, descriptor: backend.modelDescriptor)
                    }
                }
                if modelManager.state(for: draft.selectedASRBackend.modelDescriptor) != .downloaded {
                    modelRow(draft.selectedASRBackend.modelDescriptor)
                }
            } else {
                Divider()
                editableField(label: "Base URL", value: $draft.remoteASRBaseURL, placeholder: "https://api.example.com/v1")
                editableField(label: "模型名称", value: $draft.remoteASRModel, placeholder: "whisper-1")
                editableField(label: "API Key", value: $draft.remoteASRAPIKey, placeholder: "可选，仅当前运行期间使用", secure: true)
                helperText("需要提供 OpenAI 兼容的 /audio/transcriptions 接口")
            }
        }
    }

    private var processingSection: some View {
        settingsPanel {
            pickerRow(title: "输出方式", subtitle: draft.outputMode.detail) {
                VoiceSegments(options: OutputMode.allCases, selection: $draft.outputMode, title: \.name)
                    .frame(width: 320).accessibilityLabel("输出方式")
            }
            if draft.outputMode != .original {
                Divider()
                let title = draft.outputMode.isTranslation ? "翻译服务" : "整理服务"
                pickerRow(title: title, subtitle: draft.outputMode.isTranslation ? "只在需要翻译时调用" : "只整理口述，不翻译") {
                    VoiceMenu(title: title, options: draft.processorOptions,
                              selection: $draft.processor, name: \.name)
                }
                if draft.processor == .rules {
                    helperText("只去掉由逗号分隔的“嗯、呃”，保留原意和段落。无需下载模型。")
                } else if draft.processor == .spokenly {
                    helperText("Spokenly 自动去掉口头禅、处理改口并补标点。如需自定义提示词，请选 Spark 或外部 API。")
                    if modelManager.state(for: .spokenly) != .downloaded {
                        helperText("从 Hugging Face 下载约 645 MB 的 8-bit 权重，在本机以 4-bit 运行。")
                        modelRow(.spokenly)
                    }
                } else if draft.processor == .localSpark {
                    Divider()
                    pickerRow(title: "运行精度", subtitle: "共用同一份权重，4-bit 启动稍慢，生成更快") {
                        VoiceMenu(title: "本地语言模型", options: SparkPrecision.allCases,
                                  selection: $draft.sparkPrecision) { precision in
                            modelOptionName(precision.name, descriptor: .spark)
                        }
                    }
                    if modelManager.state(for: .spark) != .downloaded { modelRow(.spark) }
                } else {
                    Divider()
                    editableField(label: "Base URL", value: $draft.remoteLLMBaseURL, placeholder: "https://api.example.com/v1")
                    editableField(label: "模型名称", value: $draft.remoteLLMModel, placeholder: "模型名称")
                    editableField(label: "API Key", value: $draft.remoteLLMAPIKey, placeholder: "可选，仅当前运行期间使用", secure: true)
                    helperText("需要提供 OpenAI 兼容的 /chat/completions 接口")
                }
                if draft.outputMode == .cleanup && draft.processor.supportsInstructions {
                    Divider()
                    promptEditor
                }
            }
        }
    }

    private var modelCatalogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModelStorageSummary(inUse: inUse, locked: storageLocked, removal: $removal)
                .onAppear { Task { await modelManager.refreshStorage() } }
                .onChange(of: modelManager.downloadingModels) { _ in
                    Task { await modelManager.refreshStorage() }
                }
            stageHeader(icon: "shippingbox.fill", title: "本地模型", subtitle: "下载后在「服务」中切换")
            settingsPanel(spacing: 8) {
                pickerRow(title: "模型下载来源", subtitle: modelManager.downloadSource.detail) {
                    VoiceMenu(title: "模型下载来源", options: ModelDownloadSource.allCases,
                              selection: $modelManager.downloadSource, name: \.name)
                }
                helperText("自动选择会测试两个站点的连通性。Spokenly 和 TinyASR 固定从 Hugging Face 下载。")
                Divider()
                ForEach(LocalModelDescriptor.allCases) { descriptor in
                    if descriptor != LocalModelDescriptor.allCases.first { Divider() }
                    HStack(spacing: 12) {
                        Image(systemName: descriptor.isTextModel ? "wand.and.stars" : "waveform")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                            .frame(width: 32, height: 32)
                            .background(VoiceStyle.lilac, in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(descriptor.displayName) · \(descriptor.languageSupport)").font(.system(size: 12, weight: .medium))
                            Text(descriptor.modelID).font(.system(size: 10, design: .monospaced)).foregroundStyle(detail)
                                .lineLimit(1).truncationMode(.middle).help(descriptor.modelID)
                        }
                        Spacer(minLength: 0)
                        if let entry = modelManager.storage?[descriptor], entry.total > 0,
                           modelManager.state(for: descriptor) != .downloading {
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(storageSize(entry.total)).font(.system(size: 12, weight: .semibold))
                                if entry.shared != nil {
                                    Text(entry.hasManifest ? "含共享缓存" : "共享缓存").foregroundStyle(detail)
                                } else if entry.residual > 0 {
                                    Text(entry.hasManifest ? "含下载残留" : "下载残留").foregroundStyle(VoiceStyle.amber)
                                } else if let source = LocalModelManager.modelSource(for: descriptor) {
                                    Text(source.name).foregroundStyle(detail)
                                }
                            }.font(.system(size: 10)).monospacedDigit().fixedSize()
                        }
                        if modelManager.state(for: descriptor) != .downloaded,
                           modelManager.state(for: descriptor) != .downloading,
                           !inUse.contains(descriptor),
                           modelManager.storage?[descriptor].shared != nil {
                            VStack(alignment: .trailing, spacing: 5) {
                                downloadStatus(descriptor)
                                sharedCacheButton(descriptor)
                            }
                        } else {
                            downloadStatus(descriptor)
                        }
                    }
                }
            }
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("整理提示词").font(.system(size: 13, weight: .medium))
                    Text("默认按口述语言整理，不翻译。自定义提示词会用于所有语言。")
                        .font(.system(size: 11)).foregroundStyle(detail)
                }
                Spacer()
                Button("恢复默认") { draft.textProcessingPrompt = PromptDefaults.textProcessing }
                    .buttonStyle(.borderless).controlSize(.small)
            }
            TextEditor(text: $draft.textProcessingPrompt)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(7)
                .frame(minHeight: 116)
                .background(textBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(VoiceStyle.hairline)
                }
            helperText("例如：保留“OK，OK”这类可能表示强调的重复，不要擅自改写语气。")
        }
    }

    private func stageHeader(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(accent)
            Text(title).font(.system(size: 17, weight: .bold))
            Text(subtitle).font(.system(size: 12)).foregroundStyle(detail)
        }
    }

    private func settingsPanel<Content: View>(spacing: CGFloat = 14, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(20).voiceSurface()
    }

    private func pickerRow<PickerContent: View>(title: String, subtitle: String, @ViewBuilder picker: () -> PickerContent) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(detail)
            }
            Spacer(minLength: 12)
            picker().frame(minWidth: 140, alignment: .trailing)
        }
    }

    private func editableField(label: String, value: Binding<String>, placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(detail)
                Spacer()
                Image(systemName: secure ? "key" : "pencil")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
            }
            Group {
                if secure {
                    SecureField(placeholder, text: value)
                        .focused($focusedField, equals: label)
                } else {
                    TextField(placeholder, text: value)
                        .focused($focusedField, equals: label)
                }
            }
            .textFieldStyle(.plain).font(.system(size: 13, design: .monospaced))
            .padding(.horizontal, 10).frame(height: 34)
            .background(textBackground)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(focusedField == label ? accent : VoiceStyle.hairline, lineWidth: focusedField == label ? 1.5 : 1)
            }
        }
    }

    @ViewBuilder
    private func modelRow(_ descriptor: LocalModelDescriptor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(descriptor.displayName).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            downloadStatus(descriptor)
        }.padding(.top, 2)
    }

    private func sharedCacheButton(_ descriptor: LocalModelDescriptor) -> some View {
        Button("清除共享缓存") { removal = modelManager.storage?.request(.removeShared(descriptor)) }
            .font(.system(size: 11)).buttonStyle(.borderless).disabled(storageLocked)
    }

    @ViewBuilder
    private func storageControls(_ descriptor: LocalModelDescriptor) -> some View {
        let entry = modelManager.storage?[descriptor]
        if inUse.contains(descriptor) {
            Label("使用中", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(VoiceStyle.mint)
                .frame(width: 84).help("请先在「服务」中切换模型并保存，再移除。")
        } else if let entry {
            VStack(alignment: .trailing, spacing: 4) {
                if entry.hasManifest {
                    Button("移除") { removal = modelManager.storage?.request(.remove(descriptor)) }
                        .buttonStyle(VoiceButtonStyle(prominent: false, compact: true))
                        .help("仅移除 FnSay 的本地副本")
                }
                if entry.shared != nil { sharedCacheButton(descriptor) }
                if !entry.hasManifest && entry.shared == nil {
                    Text("外部模型").font(.caption).foregroundStyle(detail)
                }
            }
            .fixedSize().disabled(storageLocked)
        } else {
            Text("已下载").font(.caption).foregroundStyle(VoiceStyle.mint)
        }
    }

    @ViewBuilder
    private func downloadStatus(_ descriptor: LocalModelDescriptor) -> some View {
        switch modelManager.state(for: descriptor) {
        case .downloaded:
            storageControls(descriptor)
        case .downloading:
            let isPaused = modelManager.pausedModels.contains(descriptor)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 7) {
                    if let progress = modelManager.downloadProgress[descriptor], !isPaused {
                        ProgressView(value: progress).frame(width: 86)
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        if isPaused {
                            Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
                            Text("已暂停").font(.system(size: 11)).foregroundStyle(.secondary)
                        } else {
                            ProgressView().controlSize(.small)
                            Text("正在下载…").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
                let bytes = modelManager.downloadBytes[descriptor] ?? 0
                let speed = isPaused ? 0 : (modelManager.downloadSpeed[descriptor] ?? 0)
                if bytes > 0 {
                    Text("已接收 \(formatBytes(bytes)) · \(formatBytes(Int64(speed)))/s")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text("正在连接下载源…")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if let detail = modelManager.sourceSelectionDetails[descriptor] {
                    Text(detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Button {
                        modelManager.togglePause(descriptor)
                    } label: {
                        Label(isPaused ? "继续" : "暂停", systemImage: isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button {
                        modelManager.cancel(descriptor)
                    } label: {
                        Label("取消", systemImage: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.mini)
                }
            }
        case .notDownloaded:
            Button("下载") { modelManager.download(descriptor) }.buttonStyle(VoiceButtonStyle(compact: true))
        case .failed(let message):
            Button("重试") { modelManager.download(descriptor) }.buttonStyle(VoiceButtonStyle(compact: true))
            Text(message).font(.system(size: 10)).foregroundStyle(.red).lineLimit(1)
        }
    }

    private func helperText(_ text: String) -> some View {
        Label(text, systemImage: "info.circle").font(.system(size: 11)).foregroundStyle(detail)
    }

    private func modelOptionName(_ name: String, descriptor: LocalModelDescriptor) -> String {
        modelManager.state(for: descriptor) == .downloaded ? name : "\(name) · 待下载"
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        if value >= 1_024 { return String(format: "%.1f KB", value / 1_024) }
        return "\(bytes) B"
    }
}
