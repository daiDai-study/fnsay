import AVFoundation
import Foundation

final class QwenSpeechRecognitionService: SpeechRecognitionServicing {
    private let audioEngine = AVAudioEngine()
    private let client: QwenModelClient
    private var audioFile: AVAudioFile?
    private var audioURL: URL?
    private var tapInstalled = false
    private var cancelled = false
    private var localeIdentifier = "zh-CN"
    private var onTranscript: ((String, Bool) -> Void)?
    private var onState: ((RecognitionState) -> Void)?
    private var onError: ((String) -> Void)?

    var isOnDeviceRecognitionAvailable: Bool { true }
    private let backend: QwenASRBackend

    init(backend: QwenASRBackend = .mlx8bit) {
        self.backend = backend
        self.client = QwenModelClient(backend: backend)
    }

    var engineName: String {
        switch backend {
        case .mlx4bit: return "Qwen3-ASR 1.7B · MLX 4-bit"
        case .mlx8bit: return "Qwen3-ASR 1.7B · MLX 8-bit"
        case .mlx06B4bit: return "Qwen3-ASR 0.6B · MLX 4-bit"
        case .mlx06B8bit: return "Qwen3-ASR 0.6B · MLX 8-bit"
        }
    }

    func warmUp() {
        client.warmUp()
    }

    func start(
        localeIdentifier: String,
        onTranscript: @escaping (String, Bool) -> Void,
        onState: @escaping (RecognitionState) -> Void,
        onError: @escaping (String) -> Void
    ) {
        cancel()
        cancelled = false
        self.localeIdentifier = localeIdentifier
        self.onTranscript = onTranscript
        self.onState = onState
        self.onError = onError
        onState(.requestingPermission)

        AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self else { return }
                if allowed { self.beginCapture() }
                else { onError("请允许麦克风权限") }
            }
        }
    }

    func stop() {
        finishCapture()
        guard !cancelled, let audioURL else { return }
        onState?(.finishing)
        client.transcribe(audioURL: audioURL, language: modelLanguage) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.cancelled else { return }
                try? FileManager.default.removeItem(at: audioURL)
                switch result {
                case .success(let transcription):
                    self.onState?(.idle)
                    self.onTranscript?(transcription.text, true)
                case .failure(let error):
                    self.onError?(error.localizedDescription)
                }
            }
        }
    }

    func cancel() {
        cancelled = true
        finishCapture()
        if let audioURL { try? FileManager.default.removeItem(at: audioURL) }
        audioURL = nil
    }

    private func beginCapture() {
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("open-typeless-\(UUID().uuidString).wav")
        do {
            audioFile = try AVAudioFile(
                forWriting: url,
                settings: format.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            audioURL = url
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                try? self?.audioFile?.write(from: buffer)
            }
            tapInstalled = true
            audioEngine.prepare()
            try audioEngine.start()
            onState?(.recording)
        } catch {
            finishCapture()
            onError?("无法启动本地录音：\(error.localizedDescription)")
        }
    }

    private func finishCapture() {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        audioFile = nil
    }

    private var modelLanguage: String? {
        switch localeIdentifier {
        case "zh-CN": return "Chinese"
        case "en-US": return "English"
        default: return nil
        }
    }
}
