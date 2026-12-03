import Foundation
import DictationCore

/// Storage and signalling shared by the app and the keyboard extension.
///
/// If you change the bundle identifier, change `AppGroup.id` and the
/// `com.apple.security.application-groups` entries in project.yml to match.
enum AppGroup {
    static let id = "group.com.example.iggy"

    /// Falls back to private storage when the group is unreachable (the
    /// keyboard without Full Access), so swipe typing keeps working.
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }

    enum Key {
        static let settings = "settings"
        /// Unix time until which the app is listening for the keyboard.
        static let sessionExpiry = "sessionExpiry"
        /// "idle", "recording" or "processing".
        static let dictationState = "dictationState"
        static let resultText = "resultText"
        static let resultID = "resultID"
        static let resultTime = "resultTime"
        static let resultPending = "resultPending"
        static let errorText = "errorText"
        /// Text the keyboard had selected when command mode was started.
        static let commandText = "commandText"
    }

    static func loadSettings() -> DictationSettings {
        guard let data = defaults.data(forKey: Key.settings),
              let settings = try? JSONDecoder().decode(DictationSettings.self, from: data) else {
            return DictationSettings()
        }
        return settings
    }

    static func save(_ settings: DictationSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Key.settings)
    }

    static var sessionIsActive: Bool {
        defaults.double(forKey: Key.sessionExpiry) > Date().timeIntervalSince1970
    }
}

/// Cross-process signals. They carry no payload; data travels through
/// `AppGroup.defaults`.
enum Signal {
    /// Keyboard to app: start recording.
    static let start = "com.example.iggy.dictation.start"
    /// Keyboard to app: start recording a spoken instruction for the text in
    /// `AppGroup.Key.commandText`.
    static let startCommand = "com.example.iggy.dictation.startCommand"
    /// Keyboard to app: stop recording and transcribe.
    static let stop = "com.example.iggy.dictation.stop"
    /// App to keyboard: a transcript is waiting in the shared defaults.
    static let result = "com.example.iggy.dictation.result"
    /// App to keyboard: the dictation state changed.
    static let state = "com.example.iggy.dictation.state"

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
    }
}

/// Calls `handler` on the main queue whenever the named signal is posted, for
/// as long as the observer is alive.
final class SignalObserver {
    private let name: String
    private let handler: () -> Void

    init(_ name: String, handler: @escaping () -> Void) {
        self.name = name
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let target = Unmanaged<SignalObserver>.fromOpaque(observer).takeUnretainedValue()
                let handler = target.handler
                DispatchQueue.main.async { handler() }
            },
            name as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                           Unmanaged.passUnretained(self).toOpaque(),
                                           CFNotificationName(name as CFString), nil)
    }
}
