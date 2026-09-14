import AVFoundation
import Foundation
import Speech

enum RecognitionState {
    case idle
    case requestingPermission
    case recording
    case finishing
}

protocol SpeechRecognitionServicing: AnyObject {
    var isOnDeviceRecognitionAvailable: Bool { get }
    var engineName: String { get }
    func warmUp()
    func start(
        localeIdentifier: String,
        onTranscript: @escaping (String, Bool) -> Void,
        onState: @escaping (RecognitionState) -> Void,
        onError: @escaping (String) -> Void
    )
    func stop()
    func cancel()
}

extension SpeechRecognitionServicing {
    func warmUp() {}
}

final class AppleSpeechRecognitionService: SpeechRecognitionServicing {
    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false

    var isOnDeviceRecognitionAvailable: Bool {
        recognizer?.supportsOnDeviceRecognition ?? false
    }
    var engineName: String { "Apple Speech" }

    func start(
        localeIdentifier: String,
        onTranscript: @escaping (String, Bool) -> Void,
        onState: @escaping (RecognitionState) -> Void,
        onError: @escaping (String) -> Void
    ) {
        stop()
        onState(.requestingPermission)

        requestPermissions { [weak self] allowed, error in
            guard allowed else {
                DispatchQueue.main.async { onError(error ?? "需要麦克风和语音识别权限") }
                return
            }
            DispatchQueue.main.async {
                self?.beginRecognition(
                    localeIdentifier: localeIdentifier,
                    onTranscript: onTranscript,
                    onState: onState,
                    onError: onError
                )
            }
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
            request?.endAudio()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        task?.finish()
        task = nil
        request = nil
    }

    func cancel() {
        stop()
        task?.cancel()
    }

    private func requestPermissions(completion: @escaping (Bool, String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            guard speechStatus == .authorized else {
                completion(false, "请允许语音识别权限")
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { microphoneAllowed in
                completion(microphoneAllowed, microphoneAllowed ? nil : "请允许麦克风权限")
            }
        }
    }

    private func beginRecognition(
        localeIdentifier: String,
        onTranscript: @escaping (String, Bool) -> Void,
        onState: @escaping (RecognitionState) -> Void,
        onError: @escaping (String) -> Void
    ) {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        guard let recognizer, recognizer.isAvailable else {
            onError("当前语言的识别服务不可用")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        tapInstalled = true

        task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                DispatchQueue.main.async {
                    onTranscript(result.bestTranscription.formattedString, result.isFinal)
                }
            }
            if let error {
                let nsError = error as NSError
                if nsError.code != 216 && nsError.code != 301 {
                    DispatchQueue.main.async { onError("识别失败：\(error.localizedDescription)") }
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            onState(.recording)
        } catch {
            onError("无法启动麦克风：\(error.localizedDescription)")
        }
    }
}
