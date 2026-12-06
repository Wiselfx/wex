import SwiftUI
import UIKit

/// Holds the terminal above the keyboard: the terminal's bottom follows
/// `keyboardLayoutGuide`, so the grid shrinks while the keyboard shows and grows back when
/// it hides. The key bar rides on the keyboard as the terminal's input accessory.
final class TerminalContainerView: UIView {
    let terminal = TerminalUIView()
    private var keyBarHost: UIHostingController<KeyBar>?
    private lazy var bottom = terminal.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor)

    /// Space kept free under the terminal, above the keyboard (the composer).
    var bottomInset: CGFloat = 0 {
        didSet { bottom.constant = -bottomInset }
    }

    static let keyBarHeight: CGFloat = 48

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        terminal.translatesAutoresizingMaskIntoConstraints = false
        addSubview(terminal)
        // A floating or split keyboard covers little of the terminal; only a docked one
        // shortens it (an undocked one would squeeze the grid and resize it on every move).
        keyboardLayoutGuide.followsUndockedKeyboard = false
        NSLayoutConstraint.activate([
            terminal.topAnchor.constraint(equalTo: topAnchor),
            terminal.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            terminal.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            bottom,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Installs `bar` as the terminal's input accessory, on the keyboard's background.
    func installKeyBar(_ bar: KeyBar) {
        let host = UIHostingController(rootView: bar)
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        let accessory = UIInputView(
            frame: CGRect(x: 0, y: 0, width: 0, height: Self.keyBarHeight),
            inputViewStyle: .keyboard
        )
        accessory.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: accessory.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: accessory.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: accessory.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: accessory.trailingAnchor),
        ])
        keyBarHost = host
        terminal.keyBar = accessory
        terminal.reloadInputViews()
    }
}
