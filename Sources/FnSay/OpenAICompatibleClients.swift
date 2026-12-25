import AVFoundation
import Foundation

private enum CompatibleAPI {
    static func endpoint(baseURL: String, path: String) -> URL? {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { return nil }
        return URL(string: "\(base)/\(path)")
    }

    static func authorization(_ key: String, request: inout URLRequest) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    }
}

final class OpenAICompatibleSpeechRecognitionService: SpeechRecognitionServicing {
    private let audioEngine = AVAudioEngine()
    private var audioFile: AVAudioFile?
    private var audioURL: URL?
    private var tapInstalled = false
    private var session = UUID()
    private var task: URLSessionDataTask?
    private var localeIdentifier = "auto"
    private var onTranscript: ((String, Bool) -> Void)?
    private var onState: ((RecognitionState) -> Void)?
    private var onError: ((String) -> Void)?

    private let baseURL: String
    private let apiKey: String
    private let model: String

    init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }

    var isOnDeviceRecognitionAvailable: Bool { false }
    var engineName: String { model.isEmpty ? "外部 ASR API" : model }

    func start(localeIdentifier: String, onTranscript: @escaping (String, Bool) -> Void, onState: @escaping (RecognitionState) -> Void, onError: @escaping (String) -> Void) {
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
                allowed ? self.beginCapture() : onError("请允许麦克风权限")
            }
        }
    }

    func stop() {
        finishCapture()
        guard let audioURL else { return }
        let id = session
        onState?(.finishing)
        transcribe(audioURL) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                try? FileManager.default.removeItem(at: audioURL)
                self.audioURL = nil
                self.task = nil
                switch result {
                case .success(let text):
                    self.onState?(.idle)
                    self.onTranscript?(text, true)
                case .failure(let error): self.onError?(error.localizedDescription)
                }
            }
        }
    }

    func cancel() {
        session = UUID()
        task?.cancel()
        task = nil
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fnsay-\(UUID().uuidString).wav")
        do {
            audioFile = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            audioURL = url
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in try? self?.audioFile?.write(from: buffer) }
            tapInstalled = true
            audioEngine.prepare()
            try audioEngine.start()
            onState?(.recording)
        } catch {
            cancel()
            onError?("无法启动录音：\(error.localizedDescription)")
        }
    }

    private func finishCapture() {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled { audioEngine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        audioFile = nil
    }

    private func transcribe(_ audioURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = CompatibleAPI.endpoint(baseURL: baseURL, path: "audio/transcriptions") else {
            completion(.failure(APIError.invalidConfiguration)); return
        }
        let boundary = "FnSay-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        CompatibleAPI.authorization(apiKey, request: &request)
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("model", model)
        if localeIdentifier == "en-US" { field("language", "en") }
        if localeIdentifier == "zh-CN" { field("language", "zh") }
        guard let audio = try? Data(contentsOf: audioURL) else { completion(.failure(APIError.audioUnavailable)); return }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body
        task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data else {
                completion(.failure(APIError.requestFailed)); return
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = object["text"] as? String else {
                completion(.failure(APIError.invalidResponse)); return
            }
            completion(.success(text))
        }
        task?.resume()
    }
}

final class OpenAICompatibleLLMClient {
    private let baseURL: String
    private let apiKey: String
    private let model: String

    init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.model = model
    }

    func rewrite(_ text: String, instruction: String, completion: @escaping (Result<String, Error>) -> Void) -> URLSessionDataTask? {
        guard let url = CompatibleAPI.endpoint(baseURL: baseURL, path: "chat/completions"), !model.isEmpty else {
            completion(.failure(APIError.invalidConfiguration)); return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        CompatibleAPI.authorization(apiKey, request: &request)
        let prompt = "\(instruction.trimmingCharacters(in: .whitespacesAndNewlines))\n\n口述原文：\n\(text)"
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [["role": "user", "content": prompt]],
            "temperature": 0,
        ])
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = object["choices"] as? [[String: Any]],
                  choices.first?["finish_reason"] as? String != "length",
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                completion(.failure(APIError.invalidResponse)); return
            }
            completion(.success(content.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        task.resume()
        return task
    }
}

private enum APIError: LocalizedError {
    case invalidConfiguration, audioUnavailable, requestFailed, invalidResponse
    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "外部 API 配置不完整"
        case .audioUnavailable: return "无法读取录音文件"
        case .requestFailed: return "外部 API 请求失败"
        case .invalidResponse: return "外部 API 返回格式不兼容"
        }
    }
}
