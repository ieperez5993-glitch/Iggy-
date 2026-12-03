import Foundation

/// A word or phrase the user wants spelled a particular way.
public struct DictionaryEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// How the recognizer tends to write it, e.g. "iggy pay". Empty means the
    /// entry is only a spelling hint.
    public var heard: String
    /// How it should be written, e.g. "IggyPay".
    public var written: String

    public init(id: UUID = UUID(), heard: String = "", written: String) {
        self.id = id
        self.heard = heard
        self.written = written
    }
}

/// A spoken shortcut that expands into longer text.
public struct Snippet: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var trigger: String
    public var expansion: String

    public init(id: UUID = UUID(), trigger: String, expansion: String) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
    }
}

/// A named way of writing, e.g. "Email" or "Translate to Spanish". The
/// instructions are added to the AI clean-up prompt.
public struct DictationMode: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var style: WritingStyle
    /// Extra guidance for the AI, in plain language. May be empty.
    public var instructions: String

    public init(id: UUID = UUID(), name: String, style: WritingStyle, instructions: String = "") {
        self.id = id
        self.name = name
        self.style = style
        self.instructions = instructions
    }

    public static let defaults: [DictationMode] = [
        DictationMode(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Default", style: .clean),
        DictationMode(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Message", style: .clean,
                      instructions: "This is a chat message. Keep it casual and brief. No greeting or sign-off unless spoken."),
        DictationMode(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Email", style: .polished,
                      instructions: "Format as an email body with a greeting line, short paragraphs and a sign-off, using only what the speaker said."),
        DictationMode(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "Note", style: .polished,
                      instructions: "Format as notes: a short title line, then bullet points."),
        DictationMode(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, name: "Verbatim", style: .verbatim),
    ]
}

public enum TranscriptionEngine: String, Codable, CaseIterable, Sendable {
    /// Apple's speech recognizer, on device where the language supports it.
    case appleOnDevice
    /// Any server that implements the OpenAI `/audio/transcriptions` API.
    case cloudWhisper
}

public enum WritingStyle: String, Codable, CaseIterable, Sendable {
    /// Keep the words as spoken; only fix punctuation and capitals.
    case verbatim
    /// Remove false starts and repetition, keep the speaker's wording.
    case clean
    /// Tighten into polished written prose.
    case polished
}

public struct DictationSettings: Codable, Equatable, Sendable {
    public var engine: TranscriptionEngine = .appleOnDevice
    /// A locale such as "en-US", or `autoLanguage` to let a cloud engine
    /// detect the language.
    public var localeIdentifier = "en-US"
    public static let autoLanguage = "auto"
    public var removeFillers = true
    public var voiceCommands = true

    public var cloudBaseURL = "https://api.openai.com/v1"
    public var cloudModel = "whisper-1"

    public var aiCleanup = false
    public var aiModel = "claude-haiku-5-5"
    public var modes: [DictationMode] = DictationMode.defaults
    public var selectedModeID: UUID = DictationMode.defaults[0].id

    public var dictionary: [DictionaryEntry] = []
    public var snippets: [Snippet] = []

    /// How long the app keeps listening for the keyboard's mic key.
    public var sessionMinutes = 5

    public init() {}

    /// The selected mode, or the first one if the selection was deleted.
    public var activeMode: DictationMode {
        modes.first { $0.id == selectedModeID } ?? modes.first ?? DictationMode.defaults[0]
    }

    /// Spellings worth telling a recognizer about.
    public var vocabulary: [String] {
        dictionary.map(\.written).filter { !$0.isEmpty }
    }

    // Tolerates settings saved by an older version that lacks newer fields.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DictationSettings()
        engine = try c.decodeIfPresent(TranscriptionEngine.self, forKey: .engine) ?? d.engine
        localeIdentifier = try c.decodeIfPresent(String.self, forKey: .localeIdentifier) ?? d.localeIdentifier
        removeFillers = try c.decodeIfPresent(Bool.self, forKey: .removeFillers) ?? d.removeFillers
        voiceCommands = try c.decodeIfPresent(Bool.self, forKey: .voiceCommands) ?? d.voiceCommands
        cloudBaseURL = try c.decodeIfPresent(String.self, forKey: .cloudBaseURL) ?? d.cloudBaseURL
        cloudModel = try c.decodeIfPresent(String.self, forKey: .cloudModel) ?? d.cloudModel
        aiCleanup = try c.decodeIfPresent(Bool.self, forKey: .aiCleanup) ?? d.aiCleanup
        aiModel = try c.decodeIfPresent(String.self, forKey: .aiModel) ?? d.aiModel
        let savedModes = try c.decodeIfPresent([DictationMode].self, forKey: .modes) ?? []
        modes = savedModes.isEmpty ? d.modes : savedModes
        selectedModeID = try c.decodeIfPresent(UUID.self, forKey: .selectedModeID) ?? modes[0].id
        dictionary = try c.decodeIfPresent([DictionaryEntry].self, forKey: .dictionary) ?? []
        snippets = try c.decodeIfPresent([Snippet].self, forKey: .snippets) ?? []
        sessionMinutes = try c.decodeIfPresent(Int.self, forKey: .sessionMinutes) ?? d.sessionMinutes
    }
}
