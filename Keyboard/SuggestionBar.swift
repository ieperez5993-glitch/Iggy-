import UIKit

/// The strip above the keys: up to three word suggestions, or a status line
/// while dictating.
final class SuggestionBar: UIView {
    var onSelect: ((String) -> Void)?
    /// The wand button: dictate an instruction for the selected text.
    var onCommand: (() -> Void)?
    private let commandButton = UIButton(type: .system)

    private let stack = UIStackView()
    private let status = UILabel()
    private var buttons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        status.font = .systemFont(ofSize: 15, weight: .medium)
        status.textAlignment = .center
        status.textColor = .secondaryLabel
        status.adjustsFontSizeToFitWidth = true
        status.minimumScaleFactor = 0.7
        status.isHidden = true
        status.translatesAutoresizingMaskIntoConstraints = false
        addSubview(status)

        commandButton.setImage(UIImage(systemName: "wand.and.stars"), for: .normal)
        commandButton.accessibilityLabel = "Edit with voice"
        commandButton.addTarget(self, action: #selector(commandTapped), for: .touchUpInside)
        commandButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(commandButton)

        NSLayoutConstraint.activate([
            commandButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            commandButton.topAnchor.constraint(equalTo: topAnchor),
            commandButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            commandButton.widthAnchor.constraint(equalToConstant: 44),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: commandButton.leadingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            status.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            status.trailingAnchor.constraint(equalTo: commandButton.leadingAnchor),
            status.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        for _ in 0..<3 {
            let button = UIButton(type: .system)
            button.titleLabel?.font = .systemFont(ofSize: 17)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.setTitleColor(.label, for: .normal)
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            buttons.append(button)
            stack.addArrangedSubview(button)
        }
        setSuggestions([])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func setSuggestions(_ words: [String]) {
        for (index, button) in buttons.enumerated() {
            let word = index < words.count ? words[index] : nil
            button.setTitle(word, for: .normal)
            button.isEnabled = word != nil
        }
    }

    /// Shows a message in place of the suggestions; pass nil to bring them back.
    func setStatus(_ message: String?) {
        status.text = message
        status.isHidden = message == nil
        stack.isHidden = message != nil
    }

    @objc private func commandTapped() {
        onCommand?()
    }

    @objc private func tapped(_ sender: UIButton) {
        if let word = sender.title(for: .normal) { onSelect?(word) }
    }
}
