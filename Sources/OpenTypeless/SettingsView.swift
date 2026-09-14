import AppKit
import SwiftUI

struct SettingsView: View {
    private enum SettingsPage: Hashable {
        case services
        case models
    }

    @EnvironmentObject private var model: AppModel
    @StateObject private var modelManager = LocalModelManager()
    @State private var saved = false
    @State private var page: SettingsPage = .services
    @FocusState private var focusedField: String?

    private let pageBackground = Color(nsColor: .windowBackgroundColor)
    private let panelBackground = Color(nsColor: .controlBackgroundColor)
    private let textBackground = Color(nsColor: .textBackgroundColor)
    private let accent = Color(red: 0.24, green: 0.37, blue: 0.34)

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider().opacity(0.7)
            Picker("设置页面", selection: $page) {
                Label("服务", systemImage: "slider.horizontal.3").tag(SettingsPage.services)
                Label("模型", systemImage: "shippingbox").tag(SettingsPage.models)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 30)
            .padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if page == .services {
                        serviceSettings
                    } else {
                        modelCatalogSection
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.vertical, 26)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .background(pageBackground)
        .frame(minWidth: 620, minHeight: 660)
        .onAppear { modelManager.refresh() }
    }

    @ViewBuilder
    private var serviceSettings: some View {
        stageHeader(number: "01", title: "语音识别", subtitle: "ASR 是必选阶段")
        asrSection
        stageHeader(number: "02", title: "文本整理", subtitle: "可选，关闭后直接粘贴转写结果")
        processingSection
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("当前流程").font(.system(size: 12, weight: .semibold))
                Text(model.pipelineLabel).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.applySettings()
                saved = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { saved = false }
            } label: {
                Label(saved ? "已保存" : "保存设置", systemImage: saved ? "checkmark" : "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.top, 2)
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("设置").font(.system(size: 16, weight: .semibold))
                Text("选择识别与整理服务").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 18)
        .background(pageBackground)
    }

    private var asrSection: some View {
        settingsPanel {
            pickerRow(title: "识别服务", subtitle: "选择本地模型或外部 API") {
                Picker("识别服务", selection: $model.selectedASRProvider) {
                    ForEach(ASRProviderKind.allCases) { provider in Text(provider.name).tag(provider) }
                }
                .labelsHidden().pickerStyle(.menu)
            }
            if model.selectedASRProvider == .localQwen {
                Divider()
                pickerRow(title: "本地模型", subtitle: "模型文件只在本机运行") {
                    Picker("本地模型", selection: $model.selectedASRBackend) {
                        ForEach(QwenASRBackend.allCases) { backend in
                            Text(modelOptionName(backend.name, descriptor: backend.modelDescriptor)).tag(backend)
                        }
                    }
                    .labelsHidden().pickerStyle(.menu)
                }
            } else {
                Divider()
                editableField(label: "Base URL", value: $model.remoteASRBaseURL, placeholder: "https://api.example.com/v1")
                editableField(label: "模型名称", value: $model.remoteASRModel, placeholder: "whisper-1")
                editableField(label: "API Key", value: $model.remoteASRAPIKey, placeholder: "可选，仅当前运行期间使用", secure: true)
                helperText("需要提供 OpenAI 兼容的 /audio/transcriptions 接口")
            }
        }
    }

    private var processingSection: some View {
        settingsPanel {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("启用文本整理").font(.system(size: 13, weight: .medium))
                    Text(model.textProcessingEnabled ? "识别后清理口头禅和重复表达" : "识别结果将直接粘贴")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("启用文本整理", isOn: $model.textProcessingEnabled)
                    .labelsHidden().toggleStyle(.switch)
            }
            if model.textProcessingEnabled {
                Divider()
                pickerRow(title: "整理服务", subtitle: "选择本地模型或外部 API") {
                    Picker("整理服务", selection: $model.selectedTextProcessor) {
                        ForEach(TextProcessorKind.allCases) { processor in Text(processor.name).tag(processor) }
                    }
                    .labelsHidden().pickerStyle(.menu)
                }
                if model.selectedTextProcessor == .localSpark {
                    Divider()
                    pickerRow(title: "本地模型", subtitle: "模型文件只在本机运行") {
                        Picker("本地整理模型", selection: $model.selectedLocalTextModel) {
                            ForEach(LocalTextModel.allCases) { localModel in
                                Text(modelOptionName(localModel.name, descriptor: localModel.descriptor))
                                    .tag(localModel)
                            }
                        }
                        .labelsHidden().pickerStyle(.menu)
                    }
                } else {
                    Divider()
                    editableField(label: "Base URL", value: $model.remoteLLMBaseURL, placeholder: "https://api.example.com/v1")
                    editableField(label: "模型名称", value: $model.remoteLLMModel, placeholder: "模型名称")
                    editableField(label: "API Key", value: $model.remoteLLMAPIKey, placeholder: "可选，仅当前运行期间使用", secure: true)
                    helperText("需要提供 OpenAI 兼容的 /chat/completions 接口")
                }
                Divider()
                promptEditor
            }
        }
    }

    private var modelCatalogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("本地模型目录").font(.system(size: 15, weight: .semibold))
                Text("仅支持以下预定义模型").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            settingsPanel {
                pickerRow(title: "模型下载来源", subtitle: modelManager.downloadSource.detail) {
                    Picker("模型下载来源", selection: $modelManager.downloadSource) {
                        ForEach(ModelDownloadSource.allCases) { source in
                            Text(source.name).tag(source)
                        }
                    }
                    .labelsHidden().pickerStyle(.menu)
                }
                helperText("自动选择会测试两个站点的连通性；已下载模型不会重复下载。")
                Divider()
                ForEach(LocalModelDescriptor.allCases) { descriptor in
                    if descriptor != .qwenMLX4Bit { Divider() }
                    HStack(spacing: 12) {
                        Image(systemName: descriptor == .spark ? "wand.and.stars" : "waveform")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                            .frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(descriptor.displayName).font(.system(size: 12, weight: .medium))
                            Text(descriptor.modelID).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        downloadStatus(descriptor)
                    }
                }
            }
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("整理 Prompt").font(.system(size: 13, weight: .medium))
                    Text("决定哪些口语重复需要保留或删除").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("恢复默认") { model.textProcessingPrompt = PromptDefaults.textProcessing }
                    .buttonStyle(.borderless).controlSize(.small)
            }
            TextEditor(text: $model.textProcessingPrompt)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(7)
                .frame(minHeight: 116)
                .background(textBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color.primary.opacity(0.20))
                }
            helperText("例如：保留“OK，OK”这类可能表示强调的重复，不要擅自改写语气。")
        }
    }

    private func stageHeader(number: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(accent)
            Text(title).font(.system(size: 18, weight: .semibold))
            Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func settingsPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(18).background(panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.10)))
    }

    private func pickerRow<PickerContent: View>(title: String, subtitle: String, @ViewBuilder picker: () -> PickerContent) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            picker().frame(minWidth: 140, alignment: .trailing)
        }
    }

    private func editableField(label: String, value: Binding<String>, placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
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
                    .stroke(focusedField == label ? accent : Color.primary.opacity(0.20), lineWidth: focusedField == label ? 1.5 : 1)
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

    @ViewBuilder
    private func downloadStatus(_ descriptor: LocalModelDescriptor) -> some View {
        switch modelManager.state(for: descriptor) {
        case .downloaded:
            let source = LocalModelManager.modelSource(for: descriptor)?.name
            HStack(spacing: 8) {
                Label(source.map { "已下载 · \($0)" } ?? "已下载", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.green)
                Button {
                    modelManager.remove(descriptor)
                } label: {
                    Label("移除", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isRecording || model.isReviewing)
            }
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
            Button("下载") { modelManager.download(descriptor) }.buttonStyle(.bordered).controlSize(.small)
        case .failed(let message):
            Button("重试") { modelManager.download(descriptor) }.buttonStyle(.bordered).controlSize(.small)
            Text(message).font(.system(size: 10)).foregroundStyle(.red).lineLimit(1)
        }
    }

    private func helperText(_ text: String) -> some View {
        Label(text, systemImage: "info.circle").font(.system(size: 11)).foregroundStyle(.secondary)
    }

    private func modelOptionName(_ name: String, descriptor: LocalModelDescriptor) -> String {
        LocalModelManager.isDownloaded(descriptor) ? name : "\(name) · 待下载"
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        if value >= 1_024 { return String(format: "%.1f KB", value / 1_024) }
        return "\(bytes) B"
    }
}
