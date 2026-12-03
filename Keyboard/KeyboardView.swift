import UIKit

enum KeyboardPage {
    case letters, numbers, symbols
}

enum ShiftState {
    case off, on, locked
}

enum MicState {
    case idle, recording, processing
}

enum KeyKind: Equatable {
    case character(String)
    case shift, backspace, space, returnKey, globe, mic
    case page(KeyboardPage)
}

struct Key {
    let kind: KeyKind
    /// The full touch slot. Slots tile the keyboard with no gaps; the visible
    /// key cap is drawn inset from this.
    let slot: CGRect
}

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTap kind: KeyKind, at point: CGPoint)
    func keyboardView(_ view: KeyboardView, didSwipe path: [CGPoint])
    func keyboardView(_ view: KeyboardView, moveCursorBy offset: Int)
    func keyboardViewDidChangeLayout(_ view: KeyboardView)
}

/// Draws the keys and turns touches into taps, swipes, key repeat and
/// space-bar cursor movement.
final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    var page: KeyboardPage = .letters { didSet { if page != oldValue { rebuildKeys() } } }
    var shift: ShiftState = .off { didSet { if shift != oldValue { setNeedsDisplay() } } }
    var micState: MicState = .idle { didSet { if micState != oldValue { setNeedsDisplay() } } }
    var showsGlobe = true { didSet { if showsGlobe != oldValue { rebuildKeys() } } }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { setNeedsDisplay() } } }

    private(set) var keys: [Key] = []
    /// Width of one letter slot.
    private(set) var pitch: CGFloat = 0

    private enum Mode {
        case idle, tap, swipe, cursor, repeating
    }

    private var mode: Mode = .idle
    private var activeTouch: UITouch?
    private var pressedIndex: Int?
    private var startPoint = CGPoint.zero
    private var path: [CGPoint] = []
    private var cursorAnchor: CGFloat = 0
    private var repeatTimer: Timer?
    private var builtSize = CGSize.zero
    private let trail = CAShapeLayer()
    /// Widest the key area grows, in points.
    private static let maxKeyboardWidth: CGFloat = 560

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        // A fully clear view can miss touches in a keyboard extension.
        backgroundColor = UIColor(white: 0.5, alpha: 0.001)
        contentMode = .redraw
        isMultipleTouchEnabled = true
        trail.fillColor = nil
        trail.lineWidth = 6
        trail.lineCap = .round
        trail.lineJoin = .round
        trail.opacity = 0.55
        layer.addSublayer(trail)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Centres of the letter keys on the letters page, keyed by lowercase letter.
    var letterCenters: [Character: CGPoint] {
        var result: [Character: CGPoint] = [:]
        for key in KeyboardView.makeKeys(page: .letters, size: bounds.size, showsGlobe: showsGlobe).keys {
            if case .character(let text) = key.kind, text.count == 1, let character = text.first, character.isLetter {
                result[character] = CGPoint(x: key.slot.midX, y: key.slot.midY)
            }
        }
        return result
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        trail.frame = bounds
        if bounds.size != builtSize { rebuildKeys() }
    }

    private func rebuildKeys() {
        let sizeChanged = bounds.size != builtSize
        builtSize = bounds.size
        let built = KeyboardView.makeKeys(page: page, size: bounds.size, showsGlobe: showsGlobe)
        keys = built.keys
        pitch = built.pitch
        cancelTouch()
        setNeedsDisplay()
        if sizeChanged, bounds.width > 0 { delegate?.keyboardViewDidChangeLayout(self) }
    }

    private static func makeKeys(page: KeyboardPage, size: CGSize, showsGlobe: Bool) -> (keys: [Key], pitch: CGFloat) {
        guard size.width > 0, size.height > 0 else { return ([], 0) }
        // On a wide display, such as iPhone Duo's inner screen, full-width keys
        // would be too far apart to swipe, so the keys keep a phone-like
        // width and sit in the centre.
        let width = min(size.width, maxKeyboardWidth)
        let left = (size.width - width) / 2
        let pitch = width / 10
        let rowHeight = size.height / 4
        var keys: [Key] = []

        func row(_ index: Int) -> (y: CGFloat, height: CGFloat) { (CGFloat(index) * rowHeight, rowHeight) }
        func addCharacters(_ text: String, row index: Int, startX: CGFloat, width keyWidth: CGFloat) {
            let r = row(index)
            for (i, character) in text.enumerated() {
                keys.append(Key(kind: .character(String(character)),
                                slot: CGRect(x: left + startX + CGFloat(i) * keyWidth, y: r.y, width: keyWidth, height: r.height)))
            }
        }
        func add(_ kind: KeyKind, row index: Int, x: CGFloat, width keyWidth: CGFloat) {
            let r = row(index)
            keys.append(Key(kind: kind, slot: CGRect(x: left + x, y: r.y, width: keyWidth, height: r.height)))
        }

        let side = pitch * 1.4
        switch page {
        case .letters:
            addCharacters("qwertyuiop", row: 0, startX: 0, width: pitch)
            addCharacters("asdfghjkl", row: 1, startX: pitch / 2, width: pitch)
            add(.shift, row: 2, x: 0, width: side)
            addCharacters("zxcvbnm", row: 2, startX: pitch * 1.5, width: pitch)
            add(.backspace, row: 2, x: width - side, width: side)
        case .numbers:
            addCharacters("1234567890", row: 0, startX: 0, width: pitch)
            addCharacters("-/:;()$&@\"", row: 1, startX: 0, width: pitch)
            add(.page(.symbols), row: 2, x: 0, width: side)
            addCharacters(".,?!'", row: 2, startX: side + pitch * 0.1, width: (width - 2 * side - pitch * 0.2) / 5)
            add(.backspace, row: 2, x: width - side, width: side)
        case .symbols:
            addCharacters("[]{}#%^*+=", row: 0, startX: 0, width: pitch)
            addCharacters("_\\|~<>€£¥•", row: 1, startX: 0, width: pitch)
            add(.page(.numbers), row: 2, x: 0, width: side)
            addCharacters(".,?!'", row: 2, startX: side + pitch * 0.1, width: (width - 2 * side - pitch * 0.2) / 5)
            add(.backspace, row: 2, x: width - side, width: side)
        }

        var x: CGFloat = 0
        add(.page(page == .letters ? .numbers : .letters), row: 3, x: x, width: pitch * 1.3)
        x += pitch * 1.3
        if showsGlobe {
            add(.globe, row: 3, x: x, width: pitch * 1.1)
            x += pitch * 1.1
        }
        add(.mic, row: 3, x: x, width: pitch * 1.1)
        x += pitch * 1.1
        let returnWidth = pitch * 2.3
        add(.space, row: 3, x: x, width: width - x - returnWidth)
        add(.returnKey, row: 3, x: width - returnWidth, width: returnWidth)
        return (keys, pitch)
    }

    private func keyIndex(at point: CGPoint) -> Int? {
        if let index = keys.firstIndex(where: { $0.slot.contains(point) }) { return index }
        var best: Int?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (index, key) in keys.enumerated() {
            let d = hypot(point.x - key.slot.midX, point.y - key.slot.midY)
            if d < bestDistance { bestDistance = d; best = index }
        }
        return best
    }

    private func isLetter(_ key: Key) -> Bool {
        if page == .letters, case .character = key.kind { return true }
        return false
    }

    // MARK: - Drawing

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let dark = traitCollection.userInterfaceStyle == .dark
        let letterColor = dark ? UIColor(white: 1, alpha: 0.30) : UIColor.white
        let specialColor = dark ? UIColor(white: 1, alpha: 0.14) : UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1)
        let pressedColor = dark ? UIColor(white: 1, alpha: 0.50) : UIColor(white: 0.82, alpha: 1)
        let textColor = dark ? UIColor.white : UIColor.black
        trail.strokeColor = tintColor.cgColor

        for (index, key) in keys.enumerated() {
            let cap = key.slot.insetBy(dx: 3, dy: 5)
            var fill: UIColor
            switch key.kind {
            case .character, .space: fill = letterColor
            default: fill = specialColor
            }
            if key.kind == .shift, shift != .off { fill = dark ? UIColor(white: 0.9, alpha: 1) : .white }
            if key.kind == .mic, micState == .recording { fill = .systemRed }
            if index == pressedIndex, mode != .swipe { fill = pressedColor }

            // A hairline under each cap gives the keys some depth.
            UIColor(white: 0, alpha: dark ? 0.35 : 0.25).setFill()
            UIBezierPath(roundedRect: cap.offsetBy(dx: 0, dy: 1), cornerRadius: 5.5).fill()
            fill.setFill()
            UIBezierPath(roundedRect: cap, cornerRadius: 5.5).fill()

            var color = textColor
            if key.kind == .shift, shift != .off { color = .black }
            if key.kind == .mic, micState == .recording { color = .white }
            drawLabel(for: key.kind, in: cap, color: color)
        }
    }

    private func drawLabel(for kind: KeyKind, in cap: CGRect, color: UIColor) {
        var symbol: String?
        var text: String?
        var fontSize: CGFloat = 16
        switch kind {
        case .character(let value):
            let isLetter = value.first?.isLetter ?? false
            text = (isLetter && shift != .off) ? value.uppercased() : value
            fontSize = isLetter ? 23 : 21
        case .shift: symbol = shift == .locked ? "capslock.fill" : (shift == .on ? "shift.fill" : "shift")
        case .backspace: symbol = "delete.left"
        case .globe: symbol = "globe"
        case .mic: symbol = micState == .processing ? "ellipsis" : (micState == .recording ? "stop.fill" : "mic")
        case .space: text = "space"
        case .returnKey: text = returnTitle
        case .page(let target):
            switch target {
            case .letters: text = "ABC"
            case .numbers: text = "123"
            case .symbols: text = "#+="
            }
        }

        if let symbol, let image = UIImage(systemName: symbol,
                                            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)) {
            let tinted = image.withTintColor(color, renderingMode: .alwaysOriginal)
            tinted.draw(at: CGPoint(x: cap.midX - tinted.size.width / 2, y: cap.midY - tinted.size.height / 2))
        } else if let text {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: color,
            ]
            let size = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: CGPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2 - 1),
                                    withAttributes: attributes)
        }
    }

    private func updateTrail() {
        guard mode == .swipe, path.count > 1 else {
            trail.path = nil
            return
        }
        let bezier = UIBezierPath()
        let recent = path.suffix(60)
        bezier.move(to: recent[recent.startIndex])
        for point in recent.dropFirst() { bezier.addLine(to: point) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trail.path = bezier.cgPath
        CATransaction.commit()
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // A second finger landing commits the first, so fast two-thumb
            // typing does not drop letters.
            if activeTouch != nil { finishTouch(commit: true) }
            begin(touch)
        }
    }

    private func begin(_ touch: UITouch) {
        let point = touch.location(in: self)
        guard let index = keyIndex(at: point) else { return }
        activeTouch = touch
        pressedIndex = index
        startPoint = point
        path = [point]
        if keys[index].kind == .backspace {
            mode = .repeating
            delegate?.keyboardView(self, didTap: .backspace, at: point)
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
                    guard let self else { return }
                    self.delegate?.keyboardView(self, didTap: .backspace, at: point)
                }
            }
        } else {
            mode = .tap
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch), let index = pressedIndex else { return }
        let point = touch.location(in: self)
        switch mode {
        case .tap:
            let key = keys[index]
            if isLetter(key), hypot(point.x - startPoint.x, point.y - startPoint.y) > pitch * 0.55 {
                mode = .swipe
                path.append(point)
                setNeedsDisplay()
                updateTrail()
            } else if key.kind == .space, abs(point.x - startPoint.x) > 14 {
                mode = .cursor
                cursorAnchor = point.x
            }
        case .swipe:
            if let last = path.last, hypot(point.x - last.x, point.y - last.y) > 2 {
                path.append(point)
                updateTrail()
            }
        case .cursor:
            let steps = Int((point.x - cursorAnchor) / 9)
            if steps != 0 {
                cursorAnchor += CGFloat(steps) * 9
                delegate?.keyboardView(self, moveCursorBy: steps)
            }
        case .idle, .repeating:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        finishTouch(commit: true)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        finishTouch(commit: false)
    }

    private func cancelTouch() {
        if activeTouch != nil { finishTouch(commit: false) }
    }

    private func finishTouch(commit: Bool) {
        let finishedMode = mode
        let index = pressedIndex
        let swipePath = path
        repeatTimer?.invalidate()
        repeatTimer = nil
        activeTouch = nil
        pressedIndex = nil
        mode = .idle
        path = []
        trail.path = nil
        setNeedsDisplay()

        guard commit, let index, index < keys.count else { return }
        switch finishedMode {
        case .tap: delegate?.keyboardView(self, didTap: keys[index].kind, at: startPoint)
        case .swipe: delegate?.keyboardView(self, didSwipe: swipePath)
        case .idle, .cursor, .repeating: break
        }
    }
}
