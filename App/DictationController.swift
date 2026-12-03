import AVFoundation
import Foundation
import Speech
import SwiftUI
import DictationCore

struct HistoryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var text: String
    var raw: String
    var mode: String
    var seconds: Double
}

/// Owns settings, history and the record → transcribe → clean-up pipeline, for
/// both in-app dictation and requests from the keyboard.
@MainActor
final class DictationController: ObservableObject {
    enum State: String {
        case idle, recording, processing
    }

    @Published var settings: DictationSettings { didSet { if settings != oldValue { AppGroup.save(settings) } } }
    @Published private(set) var state = State.idle
    @Published private(set) var partial = ""
    @Published private(set) var sessionEnds: Date?
    @Published private(set) var history: [HistoryItem] = []
    @Published var lastText = ""
    @Published var errorMessage: String?

    private let recorder = AudioRecorder()
    private var speech: AppleSpeechEngine?
    private var captureURL: URL?
    private var captureStart = Date()
    private var commandTarget: String?
    private var forKeyboard = false
    private var observers: [SignalObserver] = []
    private var sessionTimer: Timer?

    private static var historyURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("history.json")
    }

    init() {
        settings = AppGroup.loadSettings()
        if let data = try? Data(contentsOf: Self.historyURL),
           let items = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            history = items
        }
        publishState()
        observers = [
            SignalObserver(Signal.start) { [weak self] in
                Task { @MainActor in await self?.startRecording(forKeyboard: true) }
            },
            SignalObserver(Signal.startCommand) { [weak self] in
                let target = AppGroup.defaults.string(forKey: AppGroup.Key.commandText) ?? ""
                Task { @MainActor in await self?.startRecording(forKeyboard: true, commandTarget: target) }
            },
            SignalObserver(Signal.stop) { [weak self] in
                Task { @MainActor in await self?.stopRecording() }
            },
        ]
    }

    var sessionActive: Bool { sessionEnds.map { $0 > Date() } ?? false }

    // MARK: - Permissions

    private func requestPermissions() async -> Bool {
        let microphone = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard microphone else {
            errorMessage = "Microphone access is off. Turn it on in Settings › Iggy."
            return false
        }
        if settings.engine == .appleOnDevice {
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard status == .authorized else {
                errorMessage = "Speech recognition access is off. Turn it on in Settings › Iggy."
                return false
            }
        }
        return true
    }

    // MARK: - Keyboard session

    /// Keeps the microphone open in the background so the keyboard's mic key
    /// can start a recording without leaving the current app.
    func startSession() async {
        guard await requestPermissions() else { return }
        do {
            try recorder.start()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let end = Date().addingTimeInterval(Double(settings.sessionMinutes) * 60)
        sessionEnds = end
        AppGroup.defaults.set(end.timeIntervalSince1970, forKey: AppGroup.Key.sessionExpiry)
        sessionTimer?.invalidate()
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let end = self.sessionEnds, end <= Date(), self.state == .idle else { return }
                self.endSession()
            }
        }
        publishState()
    }

    func endSession() {
        sessionTimer?.invalidate()
        sessionTimer = nil
        sessionEnds = nil
        AppGroup.defaults.set(0, forKey: AppGroup.Key.sessionExpiry)
        if state == .idle { recorder.stop() }
        publishState()
    }

    // MARK: - Recording

    func toggle() async {
        switch state {
        case .idle: await startRecording(forKeyboard: false)
        case .recording: await stopRecording()
        case .processing: break
        }
    }

    /// - Parameter commandTarget: when set, the recording is an instruction to
    ///   apply to this text (which may be empty) rather than text to insert.
    func startRecording(forKeyboard: Bool, commandTarget: String? = nil) async {
        guard state == .idle else { return }
        if !forKeyboard, !(await requestPermissions()) { return }
        self.forKeyboard = forKeyboard
        self.commandTarget = commandTarget
        errorMessage = nil
        partial = ""
        do {
            try recorder.start()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            var listener: ((AVAudioPCMBuffer) -> Void)?
            if settings.engine == .appleOnDevice {
                let engine = AppleSpeechEngine()
                engine.onPartial = { [weak self] text in self?.partial = text }
                try engine.start(localeIdentifier: settings.localeIdentifier, vocabulary: settings.vocabulary)
                speech = engine
                listener = { [weak engine] buffer in engine?.append(buffer) }
            }
            try recorder.beginCapture(to: url, onBuffer: listener)
            captureURL = url
            captureStart = Date()
            extendSession()
            setState(.recording)
        } catch {
            fail(error)
        }
    }

    func stopRecording() async {
        guard state == .recording else { return }
        recorder.endCapture()
        setState(.processing)
        let seconds = Date().timeIntervalSince(captureStart)
        let url = captureURL
        captureURL = nil
        defer { if let url { try? FileManager.default.removeItem(at: url) } }

        do {
            let raw: String
            if let engine = speech {
                raw = await engine.finish()
                speech = nil
            } else if let url {
                raw = try await CloudTranscriber.transcribe(file: url, settings: settings)
            } else {
                raw = ""
            }
            try await deliver(raw: raw, seconds: seconds)
        } catch {
            fail(error)
        }
        if !sessionActive { recorder.stop() }
    }

    /// Transcribes an audio file chosen by the user.
    func transcribeFile(_ url: URL) async {
        guard state == .idle else { return }
        errorMessage = nil
        setState(.processing)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let raw: String
            if settings.engine == .appleOnDevice {
                guard await requestPermissions() else {
                    setState(.idle)
                    return
                }
                raw = try await AppleSpeechEngine.transcribeFile(url, settings: settings)
            } else {
                raw = try await CloudTranscriber.transcribe(file: url, settings: settings)
            }
            forKeyboard = false
            commandTarget = nil
            try await deliver(raw: raw, seconds: 0)
        } catch {
            fail(error)
        }
    }

    /// Applies a typed or spoken instruction to the most recent text in the app.
    func runCommand(_ instruction: String) async {
        guard state == .idle, !instruction.isEmpty else { return }
        setState(.processing)
        do {
            lastText = try await AIWriter.runCommand(instruction, on: lastText, settings: settings)
            record(text: lastText, raw: instruction, mode: "Command", seconds: 0)
            setState(.idle)
        } catch {
            fail(error)
        }
    }

    // MARK: - Pipeline

    private func deliver(raw: String, seconds: Double) async throws {
        var text = TranscriptFormatter.format(raw, settings: settings)
        var modeName = settings.activeMode.name
        guard !text.isEmpty else {
            throw DictationError(message: "No speech was detected.")
        }

        if let target = commandTarget {
            text = try await AIWriter.runCommand(text, on: target, settings: settings)
            modeName = "Command"
        } else if settings.aiCleanup, AIWriter.isConfigured {
            // If polishing fails, the rule-based text is still worth keeping.
            if let polished = try? await AIWriter.polish(text, settings: settings) { text = polished }
        }

        lastText = text
        partial = ""
        record(text: text, raw: raw, mode: modeName, seconds: seconds)
        if forKeyboard {
            let defaults = AppGroup.defaults
            defaults.set(text, forKey: AppGroup.Key.resultText)
            defaults.set(UUID().uuidString, forKey: AppGroup.Key.resultID)
            defaults.set(Date().timeIntervalSince1970, forKey: AppGroup.Key.resultTime)
            defaults.set(true, forKey: AppGroup.Key.resultPending)
            setState(.idle)
            Signal.post(Signal.result)
        } else {
            setState(.idle)
        }
    }

    private func fail(_ error: Error) {
        speech?.cancel()
        speech = nil
        recorder.endCapture()
        errorMessage = error.localizedDescription
        if forKeyboard { AppGroup.defaults.set(error.localizedDescription, forKey: AppGroup.Key.errorText) }
        setState(.idle)
        if !sessionActive { recorder.stop() }
    }

    private func setState(_ newState: State) {
        state = newState
        publishState()
    }

    private func publishState() {
        AppGroup.defaults.set(state.rawValue, forKey: AppGroup.Key.dictationState)
        Signal.post(Signal.state)
    }

    /// Using the session pushes its end time back.
    private func extendSession() {
        guard sessionActive else { return }
        let end = Date().addingTimeInterval(Double(settings.sessionMinutes) * 60)
        sessionEnds = end
        AppGroup.defaults.set(end.timeIntervalSince1970, forKey: AppGroup.Key.sessionExpiry)
    }

    // MARK: - History

    private func record(text: String, raw: String, mode: String, seconds: Double) {
        history.insert(HistoryItem(text: text, raw: raw, mode: mode, seconds: seconds), at: 0)
        if history.count > 500 { history.removeLast(history.count - 500) }
        saveHistory()
    }

    func delete(_ item: HistoryItem) {
        history.removeAll { $0.id == item.id }
        saveHistory()
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: Self.historyURL, options: .atomic)
        }
    }

    var totalWords: Int {
        history.reduce(0) { $0 + $1.text.split(whereSeparator: { $0.isWhitespace }).count }
    }

    /// Average speaking speed over timed dictations, in words per minute.
    var wordsPerMinute: Int {
        let timed = history.filter { $0.seconds > 2 && $0.mode != "Command" }
        let seconds = timed.reduce(0) { $0 + $1.seconds }
        guard seconds > 0 else { return 0 }
        let words = timed.reduce(0) { $0 + $1.raw.split(whereSeparator: { $0.isWhitespace }).count }
        return Int(Double(words) / seconds * 60)
    }
}
