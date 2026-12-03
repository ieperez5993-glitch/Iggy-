import AVFoundation
import Foundation
import Security
import Speech
import DictationCore

// MARK: - Keychain

/// API keys live in the Keychain, never in the shared defaults.
enum Keychain {
    static let anthropicKey = "anthropic-api-key"
    static let cloudKey = "cloud-transcription-api-key"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.example.iggy",
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var request = query(account)
        request[kSecValueData as String] = Data(trimmed.utf8)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(request as CFDictionary, nil)
    }
}

// MARK: - Errors

struct DictationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Audio capture

/// Keeps the microphone open and, while capturing, writes compressed audio to
/// a file and forwards raw buffers to a listener.
final class AudioRecorder {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private(set) var isRunning = false

    func start() throws {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw DictationError(message: "No microphone input is available.")
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        endCapture()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func beginCapture(to url: URL, onBuffer: ((AVAudioPCMBuffer) -> Void)?) throws {
        let format = engine.inputNode.outputFormat(forBus: 0)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 64_000,
        ]
        let newFile = try AVAudioFile(forWriting: url, settings: settings)
        lock.lock()
        file = newFile
        self.onBuffer = onBuffer
        lock.unlock()
    }

    func endCapture() {
        lock.lock()
        file = nil // closes the file
        onBuffer = nil
        lock.unlock()
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let currentFile = file
        let listener = onBuffer
        lock.unlock()
        try? currentFile?.write(from: buffer)
        listener?(buffer)
    }
}

// MARK: - Apple speech recognition

/// Streams microphone audio into Apple's recognizer. On-device when the
/// language supports it, so audio stays on the phone.
final class AppleSpeechEngine {
    var onPartial: ((String) -> Void)?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var finished = false
    private var waiter: CheckedContinuation<String, Never>?

    static func makeRecognizer(localeIdentifier: String) throws -> SFSpeechRecognizer {
        let locale = localeIdentifier == DictationSettings.autoLanguage ? Locale.current : Locale(identifier: localeIdentifier)
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            throw DictationError(message: "Speech recognition is not available for this language right now.")
        }
        return recognizer
    }

    static func configure(_ request: SFSpeechRecognitionRequest, recognizer: SFSpeechRecognizer, vocabulary: [String]) {
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = vocabulary
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
    }

    func start(localeIdentifier: String, vocabulary: [String]) throws {
        let recognizer = try Self.makeRecognizer(localeIdentifier: localeIdentifier)
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        Self.configure(request, recognizer: recognizer, vocabulary: vocabulary)
        self.request = request
        latest = ""
        finished = false
        // Callbacks arrive on the main queue (the recognizer's default).
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                self.latest = result.bestTranscription.formattedString
                self.onPartial?(self.latest)
            }
            if error != nil || (result?.isFinal ?? false) { self.complete() }
        }
    }

    /// Called from the audio thread.
    func append(_ buffer: AVAudioPCMBuffer) {
        request?.append(buffer)
    }

    /// Ends the audio and returns the final transcript.
    @MainActor
    func finish() async -> String {
        request?.endAudio()
        if finished { return latest }
        // Do not wait forever if the recognizer never reports a final result.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.complete() }
        return await withCheckedContinuation { waiter = $0 }
    }

    func cancel() {
        task?.cancel()
        complete()
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        task = nil
        request = nil
        waiter?.resume(returning: latest)
        waiter = nil
    }

    /// Transcribes an existing audio file.
    static func transcribeFile(_ url: URL, settings: DictationSettings) async throws -> String {
        let recognizer = try makeRecognizer(localeIdentifier: settings.localeIdentifier)
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        configure(request, recognizer: recognizer, vocabulary: settings.vocabulary)
        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                } else if let error {
                    resumed = true
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

// MARK: - Cloud transcription

/// Sends audio to any server that implements OpenAI's
/// `/audio/transcriptions` API (OpenAI, Groq and others).
enum CloudTranscriber {
    static func transcribe(file: URL, settings: DictationSettings) async throws -> String {
        let key = Keychain.read(Keychain.cloudKey)
        guard !key.isEmpty else { throw DictationError(message: "Add a transcription API key in Settings.") }
        let base = settings.cloudBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + "/audio/transcriptions") else {
            throw DictationError(message: "The transcription server URL is not valid.")
        }

        let boundary = "iggy-" + UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", settings.cloudModel)
        field("response_format", "json")
        if settings.localeIdentifier != DictationSettings.autoLanguage,
           let language = Locale(identifier: settings.localeIdentifier).language.languageCode?.identifier {
            field("language", language)
        }
        if !settings.vocabulary.isEmpty {
            field("prompt", settings.vocabulary.prefix(80).joined(separator: ", "))
        }
        let name = file.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(try Data(contentsOf: file))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)

        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let detail = (json?["error"] as? [String: Any])?["message"] as? String
            throw DictationError(message: detail ?? "The transcription server returned an error.")
        }
        guard let text = json?["text"] as? String else {
            throw DictationError(message: "The transcription server sent an unexpected reply.")
        }
        return text
    }
}

// MARK: - AI polish and commands

enum AIWriter {
    static var isConfigured: Bool { !Keychain.read(Keychain.anthropicKey).isEmpty }

    static func polish(_ transcript: String, settings: DictationSettings) async throws -> String {
        try await send(CleanupRequest.body(transcript: transcript, settings: settings))
    }

    static func runCommand(_ instruction: String, on text: String, settings: DictationSettings) async throws -> String {
        try await send(CleanupRequest.commandBody(instruction: instruction, text: text, settings: settings))
    }

    private static func send(_ body: Data) async throws -> String {
        let key = Keychain.read(Keychain.anthropicKey)
        guard !key.isEmpty else { throw DictationError(message: "Add an Anthropic API key in Settings.") }
        var request = URLRequest(url: CleanupRequest.endpoint, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(CleanupRequest.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let (data, _) = try await URLSession.shared.data(for: request)
        do {
            return try CleanupRequest.parse(data)
        } catch CleanupRequest.ParseError.api(let message) {
            throw DictationError(message: message)
        } catch {
            throw DictationError(message: "The AI service sent an unexpected reply.")
        }
    }
}
