import SwiftUI
import DictationCore

struct ModesView: View {
    @EnvironmentObject private var controller: DictationController

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($controller.settings.modes) { $mode in
                        NavigationLink(mode.name.isEmpty ? "Untitled" : mode.name) {
                            Form {
                                TextField("Name", text: $mode.name)
                                Picker("Style", selection: $mode.style) {
                                    Text("Verbatim").tag(WritingStyle.verbatim)
                                    Text("Clean").tag(WritingStyle.clean)
                                    Text("Polished").tag(WritingStyle.polished)
                                }
                                Section("Instructions for the AI") {
                                    TextEditor(text: $mode.instructions).frame(minHeight: 140)
                                }
                            }
                            .navigationTitle("Mode")
                        }
                    }
                    .onDelete { offsets in
                        guard controller.settings.modes.count > offsets.count else { return }
                        controller.settings.modes.remove(atOffsets: offsets)
                    }
                } footer: {
                    Text("A mode shapes how AI clean-up writes: an email, a chat message, notes, a translation. Instructions apply when AI clean-up is on in Settings.")
                }
            }
            .navigationTitle("Modes")
            .toolbar {
                Button { controller.settings.modes.append(DictationMode(name: "New mode", style: .clean)) } label: {
                    Label("Add mode", systemImage: "plus")
                }
            }
        }
    }
}

struct DictionaryView: View {
    @EnvironmentObject private var controller: DictationController

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($controller.settings.dictionary) { $entry in
                        VStack(alignment: .leading) {
                            TextField("Written as, e.g. IggyPay", text: $entry.written).autocorrectionDisabled()
                            TextField("Heard as (optional), e.g. iggy pay", text: $entry.heard)
                                .font(.footnote).autocorrectionDisabled().textInputAutocapitalization(.never)
                        }
                    }
                    .onDelete { controller.settings.dictionary.remove(atOffsets: $0) }
                    Button("Add word") { controller.settings.dictionary.append(DictionaryEntry(written: "")) }
                } header: {
                    Text("Words")
                } footer: {
                    Text("Names and jargon. They are sent to the recognizer as hints, fixed in transcripts, and can be swiped on the keyboard.")
                }
                Section {
                    ForEach($controller.settings.snippets) { $snippet in
                        VStack(alignment: .leading) {
                            TextField("Say, e.g. my email address", text: $snippet.trigger)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                            TextField("Insert", text: $snippet.expansion, axis: .vertical).font(.footnote).autocorrectionDisabled()
                        }
                    }
                    .onDelete { controller.settings.snippets.remove(atOffsets: $0) }
                    Button("Add snippet") { controller.settings.snippets.append(Snippet(trigger: "", expansion: "")) }
                } header: {
                    Text("Snippets")
                } footer: {
                    Text("Say the phrase and Iggy inserts the text.")
                }
            }
            .navigationTitle("Dictionary")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var controller: DictationController
    @State private var anthropicKey = Keychain.read(Keychain.anthropicKey)
    @State private var cloudKey = Keychain.read(Keychain.cloudKey)

    private static let languages: [(String, String)] = [
        ("en-US", "English (US)"), ("en-GB", "English (UK)"), ("es-ES", "Spanish (Spain)"), ("es-MX", "Spanish (Mexico)"),
        ("fr-FR", "French"), ("de-DE", "German"), ("it-IT", "Italian"), ("pt-BR", "Portuguese (Brazil)"),
        ("nl-NL", "Dutch"), ("ja-JP", "Japanese"), ("ko-KR", "Korean"), ("zh-CN", "Chinese (Mandarin)"), ("hi-IN", "Hindi"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink("Set up the keyboard") { SetupGuideView() }
                }
                Section {
                    Picker("Engine", selection: $controller.settings.engine) {
                        Text("On device (Apple)").tag(TranscriptionEngine.appleOnDevice)
                        Text("Cloud (Whisper API)").tag(TranscriptionEngine.cloudWhisper)
                    }
                    Picker("Language", selection: $controller.settings.localeIdentifier) {
                        if controller.settings.engine == .cloudWhisper {
                            Text("Detect automatically").tag(DictationSettings.autoLanguage)
                        }
                        ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    if controller.settings.engine == .cloudWhisper {
                        TextField("Server URL", text: $controller.settings.cloudBaseURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Model", text: $controller.settings.cloudModel)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("API key", text: $cloudKey)
                            .onChange(of: cloudKey) { _, value in Keychain.write(value, account: Keychain.cloudKey) }
                    }
                } header: {
                    Text("Transcription")
                } footer: {
                    Text(controller.settings.engine == .appleOnDevice
                         ? "Audio stays on your iPhone for languages Apple supports on device."
                         : "Audio is sent to the server you enter. Works with OpenAI, Groq and other services that offer the OpenAI transcription API.")
                }
                Section {
                    Toggle("AI clean-up", isOn: $controller.settings.aiCleanup)
                    SecureField("Anthropic API key", text: $anthropicKey)
                        .onChange(of: anthropicKey) { _, value in Keychain.write(value, account: Keychain.anthropicKey) }
                    TextField("Model", text: $controller.settings.aiModel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("AI")
                } footer: {
                    Text("Clean-up rewrites each transcript in the selected mode. The key also enables voice commands (the wand on the keyboard). Transcript text is sent to Anthropic.")
                }
                Section("Text") {
                    Toggle("Remove um and uh", isOn: $controller.settings.removeFillers)
                    Toggle("Voice commands", isOn: $controller.settings.voiceCommands)
                    Text("Say “new line”, “new paragraph” or “scratch that”.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Keyboard session") {
                    Stepper("Listen for \(controller.settings.sessionMinutes) min", value: $controller.settings.sessionMinutes, in: 1...30)
                }
            }
            .navigationTitle("Settings")
            .onChange(of: controller.settings.engine) { _, engine in
                if engine == .appleOnDevice, controller.settings.localeIdentifier == DictationSettings.autoLanguage {
                    controller.settings.localeIdentifier = "en-US"
                }
            }
        }
    }
}

struct SetupGuideView: View {
    var body: some View {
        List {
            Section("Add the keyboard") {
                Text("1. Open Settings › General › Keyboard › Keyboards › Add New Keyboard.")
                Text("2. Choose Iggy.")
                Text("3. Tap Iggy in the list and turn on Allow Full Access. Swipe typing works without it; dictation needs it so the keyboard can talk to this app.")
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Settings", destination: url)
                }
            }
            Section("Swipe typing") {
                Text("Slide your finger from letter to letter and lift. Alternatives appear above the keys.")
                Text("Backspace right after a swipe removes the whole word. Drag along the space bar to move the cursor. Tap shift twice for caps lock.")
            }
            Section("Dictating") {
                Text("Tap the mic on the keyboard. The first time, Iggy opens to start a session; swipe back to your app and tap the mic again to talk, and once more to finish.")
                Text("Select text and tap the wand to change it by voice, for example “make this friendlier”.")
            }
            Section("Privacy") {
                Text("Iggy has no server and collects nothing. What you type never leaves the keyboard. Audio and transcripts go only to the services you turn on in Settings.")
            }
        }
        .navigationTitle("Setup")
    }
}
