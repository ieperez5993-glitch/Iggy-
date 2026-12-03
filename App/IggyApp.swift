import SwiftUI

@main
struct IggyApp: App {
    @StateObject private var controller = DictationController()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(controller)
                .onOpenURL { url in
                    // The keyboard opens iggy://dictate when no session is running.
                    if url.host == "dictate" { Task { await controller.startSession() } }
                }
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            DictateView().tabItem { Label("Dictate", systemImage: "mic.fill") }
            HistoryView().tabItem { Label("History", systemImage: "clock") }
            ModesView().tabItem { Label("Modes", systemImage: "slider.horizontal.3") }
            DictionaryView().tabItem { Label("Dictionary", systemImage: "character.book.closed") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
