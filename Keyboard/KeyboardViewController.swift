import UIKit
import SwipeCore
import DictationCore

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate {
    private let keyboardView = KeyboardView()
    private let bar = SuggestionBar()
    private var heightConstraint: NSLayoutConstraint?

    // Decoding
    private let buildQueue = DispatchQueue(label: "iggy.keyboard.build", qos: .userInitiated)
    private var lexicon: Lexicon?
    private var swipeDecoder: SwipeDecoder?
    private var tapDecoder: TapDecoder?
    private var builtLayout: KeyboardLayout?
    private var learned: [String: Int] = [:]
    private var keptLiterals = Set<String>()

    // Editing state
    private enum LastAction {
        case none
        /// A swiped word; `inserted` includes any space added before it.
        case swipe(inserted: String, word: String, alternatives: [String])
        case autocorrect(original: String, corrected: String)
    }

    private var lastAction = LastAction.none
    /// Letters tapped since the last word boundary, with where each tap landed.
    private var typedWord = ""
    private var tapPoints: [Point] = []
    private var lastShiftTap = Date.distantPast

    // Dictation
    private var observers: [SignalObserver] = []
    private var insertedResultID: String?
    private var statusResetWork: DispatchWorkItem?

    private static let learnedKey = "learnedWords"

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.delegate = self
        bar.onSelect = { [weak self] in self?.applySuggestion($0) }
        bar.onCommand = { [weak self] in self?.startCommandMode() }

        for subview in [bar, keyboardView] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 42),
            keyboardView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        learned = UserDefaults.standard.dictionary(forKey: Self.learnedKey) as? [String: Int] ?? [:]
        loadLexicon()

        observers = [
            SignalObserver(Signal.result) { [weak self] in self?.insertPendingResult() },
            SignalObserver(Signal.state) { [weak self] in self?.refreshDictationState() },
        ]
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if heightConstraint == nil {
            let constraint = view.heightAnchor.constraint(equalToConstant: 258)
            constraint.priority = UILayoutPriority(999)
            constraint.isActive = true
            heightConstraint = constraint
        }
        refreshDictationState()
        insertPendingResult()
        updateAutoShift()
        updateReturnTitle()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keyboardView.showsGlobe = needsInputModeSwitchKey
        let landscape = view.bounds.width > view.bounds.height * 2.2
        heightConstraint?.constant = landscape ? 198 : 258
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateReturnTitle()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        updateAutoShift()
    }

    // MARK: - Decoder setup

    private func loadLexicon() {
        let extraWords = hasFullAccess ? AppGroup.loadSettings().vocabulary : []
        buildQueue.async { [weak self] in
            guard let base = try? Lexicon.bundled() else { return }
            let lexicon = base.adding(words: extraWords)
            DispatchQueue.main.async {
                self?.lexicon = lexicon
                self?.rebuildDecodersIfNeeded()
            }
        }
    }

    func keyboardViewDidChangeLayout(_ view: KeyboardView) {
        rebuildDecodersIfNeeded()
    }

    private func rebuildDecodersIfNeeded() {
        guard let lexicon, keyboardView.pitch > 0 else { return }
        var centers: [Character: Point] = [:]
        for (letter, center) in keyboardView.letterCenters {
            centers[letter] = Point(x: Float(center.x), y: Float(center.y))
        }
        let layout = KeyboardLayout(centersInPoints: centers, keyWidth: Float(keyboardView.pitch))
        guard layout != builtLayout else { return }
        builtLayout = layout
        buildQueue.async { [weak self] in
            let swipe = SwipeDecoder(lexicon: lexicon, layout: layout)
            let tap = TapDecoder(lexicon: lexicon, layout: layout)
            DispatchQueue.main.async {
                guard let self, self.builtLayout == layout else { return }
                self.swipeDecoder = swipe
                self.tapDecoder = tap
            }
        }
    }

    // MARK: - Key handling

    func keyboardView(_ view: KeyboardView, didTap kind: KeyKind, at point: CGPoint) {
        let proxy = textDocumentProxy
        switch kind {
        case .character(let value):
            insertCharacter(value, at: point)
        case .space:
            handleSpace()
        case .backspace:
            handleBackspace()
        case .returnKey:
            resetWord()
            lastAction = .none
            proxy.insertText("\n")
        case .shift:
            let now = Date()
            if now.timeIntervalSince(lastShiftTap) < 0.35 {
                keyboardView.shift = .locked
            } else {
                keyboardView.shift = keyboardView.shift == .off ? .on : .off
            }
            lastShiftTap = now
            return
        case .page(let page):
            keyboardView.page = page
            return
        case .globe:
            advanceToNextInputMode()
            return
        case .mic:
            toggleDictation()
            return
        }
        updateAutoShift()
        updateSuggestions()
    }

    private func insertCharacter(_ value: String, at point: CGPoint) {
        let proxy = textDocumentProxy
        let isLetter = value.first?.isLetter ?? false
        if isLetter {
            // Typing straight after a swiped word starts a new word.
            if case .swipe = lastAction { proxy.insertText(" ") }
            let text = keyboardView.shift == .off ? value : value.uppercased()
            proxy.insertText(text)
            typedWord += text
            tapPoints.append(Point(x: Float(point.x), y: Float(point.y)))
        } else {
            if ".,?!".contains(value), let before = proxy.documentContextBeforeInput, before.hasSuffix(" "),
               before.dropLast().last?.isLetter == true {
                // Punctuation hugs the word before it.
                proxy.deleteBackward()
            }
            proxy.insertText(value)
            resetWord()
            if keyboardView.page != .letters, value == "'" { keyboardView.page = .letters }
        }
        lastAction = .none
    }

    private func handleSpace() {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""

        if wordIsInSync(before), !keptLiterals.contains(typedWord.lowercased()),
           let corrected = tapDecoder?.correction(typed: typedWord, taps: tapPoints) {
            let original = typedWord
            let replacement = matchCase(of: original, corrected)
            for _ in 0..<original.count { proxy.deleteBackward() }
            proxy.insertText(replacement + " ")
            lastAction = .autocorrect(original: original, corrected: replacement)
        } else if before.hasSuffix(" "), let previous = before.dropLast().last, previous.isLetter || previous.isNumber {
            // Double space makes a full stop.
            proxy.deleteBackward()
            proxy.insertText(". ")
            lastAction = .none
        } else {
            proxy.insertText(" ")
            lastAction = .none
        }
        resetWord()
        if keyboardView.page != .letters { keyboardView.page = .letters }
    }

    private func handleBackspace() {
        let proxy = textDocumentProxy
        switch lastAction {
        case .swipe(let inserted, let word, _):
            // One backspace removes the whole swiped word.
            for _ in 0..<inserted.count { proxy.deleteBackward() }
            learn(word, by: -1)
        case .autocorrect(let original, let corrected):
            // Undo the correction and remember the user's spelling.
            for _ in 0..<(corrected.count + 1) { proxy.deleteBackward() }
            proxy.insertText(original + " ")
            keptLiterals.insert(original.lowercased())
        case .none:
            proxy.deleteBackward()
            if !typedWord.isEmpty {
                typedWord.removeLast()
                tapPoints.removeLast()
            }
        }
        lastAction = .none
    }

    func keyboardView(_ view: KeyboardView, moveCursorBy offset: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        resetWord()
        lastAction = .none
    }

    // MARK: - Swipe

    func keyboardView(_ view: KeyboardView, didSwipe path: [CGPoint]) {
        guard let decoder = swipeDecoder else { return }
        let points = path.map { Point(x: Float($0.x), y: Float($0.y)) }
        let learned = self.learned
        let candidates = decoder.decode(path: points, limit: 4) { word in
            guard let count = learned[word.lowercased()], count > 0 else { return 0 }
            return min(1.5, 0.4 * Float(log(Double(1 + count))))
        }
        guard let best = candidates.first else { return }

        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        let needsSpace = before.last.map { !$0.isWhitespace && !"([{\"“‘/-@#".contains($0) } ?? false
        let word = applyShift(to: best.word)
        let inserted = (needsSpace ? " " : "") + word
        proxy.insertText(inserted)
        learn(best.word, by: 1)

        resetWord()
        lastAction = .swipe(inserted: inserted, word: best.word,
                            alternatives: candidates.dropFirst().map { applyShift(to: $0.word) })
        updateAutoShift()
        updateSuggestions()
    }

    private func applyShift(to word: String) -> String {
        switch keyboardView.shift {
        case .off: return word
        case .on: return word.prefix(1).uppercased() + word.dropFirst()
        case .locked: return word.uppercased()
        }
    }

    private func matchCase(of original: String, _ word: String) -> String {
        guard let first = original.first, first.isUppercase else { return word }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    private func learn(_ word: String, by delta: Int) {
        let key = word.lowercased()
        let count = max(0, (learned[key] ?? 0) + delta)
        learned[key] = count == 0 ? nil : count
        UserDefaults.standard.set(learned, forKey: Self.learnedKey)
    }

    // MARK: - Suggestions

    private func updateSuggestions() {
        if case .swipe(_, _, let alternatives) = lastAction {
            bar.setSuggestions(alternatives)
            return
        }
        guard let lexicon, wordIsInSync(textDocumentProxy.documentContextBeforeInput ?? "") else {
            bar.setSuggestions([])
            return
        }
        var words: [String] = []
        if let corrected = tapDecoder?.correction(typed: typedWord, taps: tapPoints) {
            words.append(matchCase(of: typedWord, corrected))
        }
        for completion in lexicon.completions(prefix: typedWord, limit: 3) {
            let cased = matchCase(of: typedWord, completion)
            if !words.contains(cased) { words.append(cased) }
        }
        bar.setSuggestions(Array(words.prefix(3)))
    }

    private func applySuggestion(_ word: String) {
        let proxy = textDocumentProxy
        if case .swipe(let inserted, let previous, let alternatives) = lastAction {
            let prefix = inserted.hasPrefix(" ") ? " " : ""
            for _ in 0..<inserted.count { proxy.deleteBackward() }
            proxy.insertText(prefix + word)
            learn(previous, by: -1)
            learn(word, by: 2)
            let shown = String(inserted.dropFirst(prefix.count))
            lastAction = .swipe(inserted: prefix + word, word: word,
                                alternatives: alternatives.map { $0 == word ? shown : $0 })
        } else {
            if wordIsInSync(proxy.documentContextBeforeInput ?? "") {
                for _ in 0..<typedWord.count { proxy.deleteBackward() }
            }
            proxy.insertText(word + " ")
            learn(word, by: 1)
            resetWord()
            lastAction = .none
        }
        updateAutoShift()
        updateSuggestions()
    }

    /// True when `typedWord` is exactly the word fragment before the cursor.
    private func wordIsInSync(_ before: String) -> Bool {
        guard !typedWord.isEmpty, before.hasSuffix(typedWord) else { return false }
        let preceding = before.dropLast(typedWord.count).last
        return !(preceding?.isLetter ?? false)
    }

    private func resetWord() {
        typedWord = ""
        tapPoints = []
    }

    // MARK: - Shift and return key

    private func updateAutoShift() {
        guard keyboardView.page == .letters, keyboardView.shift != .locked else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let capitalize: Bool
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none:
            capitalize = false
        case .allCharacters:
            capitalize = true
        case .words:
            capitalize = before.last?.isWhitespace ?? true
        default:
            let trimmed = before
            if trimmed.isEmpty || trimmed.last == "\n" {
                capitalize = true
            } else if trimmed.last == " " {
                let previous = trimmed.reversed().first { $0 != " " }
                capitalize = previous.map { ".!?\n".contains($0) } ?? true
            } else {
                capitalize = false
            }
        }
        keyboardView.shift = capitalize ? .on : .off
    }

    private func updateReturnTitle() {
        let title: String
        switch textDocumentProxy.returnKeyType ?? .default {
        case .go: title = "go"
        case .search, .google, .yahoo: title = "search"
        case .send: title = "send"
        case .done: title = "done"
        case .next: title = "next"
        case .join: title = "join"
        case .continue: title = "continue"
        default: title = "return"
        }
        keyboardView.returnTitle = title
    }

    // MARK: - Dictation

    private func toggleDictation() {
        guard requireFullAccess() else { return }
        switch AppGroup.defaults.string(forKey: AppGroup.Key.dictationState) ?? "idle" {
        case "recording" where AppGroup.sessionIsActive:
            Signal.post(Signal.stop)
        case "processing" where AppGroup.sessionIsActive:
            break
        default:
            if AppGroup.sessionIsActive {
                Signal.post(Signal.start)
            } else {
                openContainingApp()
            }
        }
    }

    /// Wand button: record a spoken instruction and apply it to the selection
    /// (or write new text if nothing is selected).
    private func startCommandMode() {
        guard requireFullAccess() else { return }
        guard AppGroup.sessionIsActive else {
            openContainingApp()
            return
        }
        guard (AppGroup.defaults.string(forKey: AppGroup.Key.dictationState) ?? "idle") == "idle" else { return }
        AppGroup.defaults.set(textDocumentProxy.selectedText ?? "", forKey: AppGroup.Key.commandText)
        Signal.post(Signal.startCommand)
    }

    private func requireFullAccess() -> Bool {
        if hasFullAccess { return true }
        flashStatus("Turn on Allow Full Access in Settings to dictate")
        return false
    }

    private func refreshDictationState() {
        guard hasFullAccess, AppGroup.sessionIsActive else {
            keyboardView.micState = .idle
            return
        }
        statusResetWork?.cancel()
        switch AppGroup.defaults.string(forKey: AppGroup.Key.dictationState) ?? "idle" {
        case "recording":
            keyboardView.micState = .recording
            bar.setStatus("Listening… tap the mic to finish")
        case "processing":
            keyboardView.micState = .processing
            bar.setStatus("Transcribing…")
        default:
            keyboardView.micState = .idle
            if let error = AppGroup.defaults.string(forKey: AppGroup.Key.errorText), !error.isEmpty {
                AppGroup.defaults.removeObject(forKey: AppGroup.Key.errorText)
                flashStatus(error)
            } else {
                bar.setStatus(nil)
            }
        }
    }

    private func insertPendingResult() {
        guard hasFullAccess else { return }
        let defaults = AppGroup.defaults
        guard defaults.bool(forKey: AppGroup.Key.resultPending),
              let id = defaults.string(forKey: AppGroup.Key.resultID), id != insertedResultID,
              let text = defaults.string(forKey: AppGroup.Key.resultText), !text.isEmpty else { return }
        // A transcript that has been waiting a while may belong to another
        // text field; leave it in the app's history instead.
        guard Date().timeIntervalSince1970 - defaults.double(forKey: AppGroup.Key.resultTime) < 60 else { return }
        insertedResultID = id
        defaults.set(false, forKey: AppGroup.Key.resultPending)

        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        let hasSelection = !(proxy.selectedText ?? "").isEmpty
        let needsSpace = !hasSelection && (before.last.map { !$0.isWhitespace } ?? false)
        proxy.insertText((needsSpace ? " " : "") + text)
        resetWord()
        lastAction = .none
        updateAutoShift()
        updateSuggestions()
    }

    private func flashStatus(_ message: String) {
        bar.setStatus(message)
        statusResetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.bar.setStatus(nil) }
        statusResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// Opens the app so it can start a listening session. Keyboards cannot use
    /// the microphone themselves, and extensions have no public API to open
    /// their app, so this goes through the responder chain. Verify on a device
    /// after each iOS update.
    private func openContainingApp() {
        guard let url = URL(string: "iggy://dictate") else { return }
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector), NSStringFromClass(type(of: current)).contains("Application") {
                typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let implementation = unsafeBitCast(current.method(for: selector), to: OpenURL.self)
                implementation(current, selector, url as NSURL, NSDictionary(), nil)
                return
            }
            responder = current.next
        }
        flashStatus("Open the Iggy app and tap Start Session")
    }
}
