import SwiftUI
import UniformTypeIdentifiers
import DictationCore

struct DictateView: View {
    @EnvironmentObject private var controller: DictationController
    @State private var importing = false
    @State private var command = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    sessionCard
                    modePicker
                    recordButton
                    if let message = controller.errorMessage {
                        Text(message).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    resultCard
                    stats
                }
                .padding()
            }
            .navigationTitle("Iggy")
            .toolbar {
                Button { importing = true } label: { Label("Transcribe a file", systemImage: "waveform.badge.plus") }
                    .disabled(controller.state != .idle)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .movie]) { result in
                if case .success(let url) = result { Task { await controller.transcribeFile(url) } }
            }
        }
    }

    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.sessionActive, let end = controller.sessionEnds {
                Label("Keyboard session is on", systemImage: "dot.radiowaves.left.and.right").font(.headline)
                Text("Go back to the app you were typing in and tap the mic on the Iggy keyboard. Listening ends \(end, style: .relative) from now unless you keep dictating.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("End session", role: .destructive) { controller.endSession() }
            } else {
                Label("Dictate from the keyboard", systemImage: "keyboard").font(.headline)
                Text("iOS does not let keyboards use the microphone, so Iggy listens from here while you type elsewhere. Start a session, then switch back to your app.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Start session") { Task { await controller.startSession() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var modePicker: some View {
        Picker("Mode", selection: $controller.settings.selectedModeID) {
            ForEach(controller.settings.modes) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.menu)
    }

    private var recordButton: some View {
        Button {
            Task { await controller.toggle() }
        } label: {
            ZStack {
                Circle()
                    .fill(controller.state == .recording ? Color.red : Color.accentColor)
                    .frame(width: 96, height: 96)
                if controller.state == .processing {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: controller.state == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 36)).foregroundStyle(.white)
                }
            }
        }
        .disabled(controller.state == .processing)
        .accessibilityLabel(controller.state == .recording ? "Stop" : "Start dictation")
    }

    @ViewBuilder
    private var resultCard: some View {
        if controller.state == .recording, !controller.partial.isEmpty {
            Text(controller.partial).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        } else if !controller.lastText.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(controller.lastText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button { UIPasteboard.general.string = controller.lastText } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Spacer()
                    ShareLink(item: controller.lastText)
                }
                if AIWriter.isConfigured {
                    HStack {
                        TextField("Edit with a command, e.g. make it shorter", text: $command)
                            .textFieldStyle(.roundedBorder)
                        Button("Apply") {
                            let instruction = command
                            command = ""
                            Task { await controller.runCommand(instruction) }
                        }
                        .disabled(command.isEmpty || controller.state != .idle)
                    }
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var stats: some View {
        HStack {
            stat("\(controller.totalWords)", "words dictated")
            stat("\(controller.wordsPerMinute)", "words per minute")
            stat("\(controller.history.count)", "dictations")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct HistoryView: View {
    @EnvironmentObject private var controller: DictationController
    @State private var search = ""

    private var items: [HistoryItem] {
        search.isEmpty ? controller.history : controller.history.filter { $0.text.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text).lineLimit(6)
                        Text("\(item.mode) · \(item.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .contextMenu {
                        Button("Copy") { UIPasteboard.general.string = item.text }
                        Button("Copy original transcript") { UIPasteboard.general.string = item.raw }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { controller.delete(item) }
                    }
                }
            }
            .overlay { if items.isEmpty { ContentUnavailableView("No dictations yet", systemImage: "clock") } }
            .searchable(text: $search)
            .navigationTitle("History")
            .toolbar {
                Button("Clear", role: .destructive) { controller.clearHistory() }.disabled(controller.history.isEmpty)
            }
        }
    }
}
