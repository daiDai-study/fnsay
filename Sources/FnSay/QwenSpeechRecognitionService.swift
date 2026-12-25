import AVFoundation
import Foundation

final class QwenSpeechRecognitionService: SpeechRecognitionServicing {
    private let audioEngine = AVAudioEngine()
    private let client: QwenModelClient
    private var audioFile: AVAudioFile?
    private var audioURL: URL?
    private var tapInstalled = false
    private var session = UUID()
    private var localeIdentifier = "auto"
    private var onTranscript: ((String, Bool) -> Void)?
    private var onState: ((RecognitionState) -> Void)?
    private var onError: ((String) -> Void)?

    var isOnDeviceRecognitionAvailable: Bool { true }
    private(set) var lastTiming: RecognitionTiming?
    let backend: LocalASRBackend

    init(backend: LocalASRBackend = .mlx8bit) {
        self.backend = backend
        self.client = QwenModelClient(backend: backend)
    }

    var engineName: String { backend.name }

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
        let id = session
        self.localeIdentifier = localeIdentifier
        self.onTranscript = onTranscript
        self.onState = onState
        self.onError = onError
        onState(.requestingPermission)

        AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                if allowed { self.beginCapture() }
                else { onError("请允许麦克风权限") }
            }
        }
    }

    func stop() {
        let stopped = ProcessInfo.processInfo.systemUptime
        let duration = finishCapture()
        let stopTime = ProcessInfo.processInfo.systemUptime - stopped
        guard let audioURL else { return }
        let id = session
        onState?(.finishing)
        client.transcribe(audioURL: audioURL, language: modelLanguage) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                try? FileManager.default.removeItem(at: audioURL)
                self.audioURL = nil
                switch result {
                case .success(let transcription):
                    self.lastTiming = RecognitionTiming(
                        audio: duration, stop: stopTime, worker: transcription.seconds,
                        audioRead: transcription.audioSeconds, prefetch: transcription.prefetch,
                        prefetchPercent: transcription.prefetchPercent, prefetchSeconds: transcription.prefetchSeconds
                    )
                    self.onState?(.idle)
                    self.onTranscript?(transcription.text, true)
                case .failure(let error):
                    self.onError?(error.localizedDescription)
                }
            }
        }
    }

    func cancel() {
        session = UUID()
        lastTiming = nil
        finishCapture()
        if let audioURL { try? FileManager.default.removeItem(at: audioURL) }
        audioURL = nil
    }

    private func beginCapture() {
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            onError?("没有可用的麦克风，请检查声音输入设备")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fnsay-\(UUID().uuidString).wav")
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
            client.setRecording(true)
            onState?(.recording)
        } catch {
            cancel()
            onError?("无法启动本地录音：\(error.localizedDescription)")
        }
    }

    @discardableResult
    private func finishCapture() -> Double {
        if tapInstalled { client.setRecording(false) }
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        guard let file = audioFile else { return 0 }
        audioFile = nil
        return Double(file.length) / file.processingFormat.sampleRate
    }

    private var modelLanguage: String? {
        switch localeIdentifier {
        case "zh-CN": return "Chinese"
        case "en-US": return "English"
        default: return nil
        }
    }
}
