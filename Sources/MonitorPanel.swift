import Cocoa

/// Botão que avisa quando o mouse entra e sai (para mostrar a dica com o nome).
final class HoverButton: NSButton {
    var hint = ""
    var onHint: ((String?, NSView) -> Void)?
    var displayID: CGDirectDisplayID = 0
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { onHint?(hint, self) }
    override func mouseExited(with event: NSEvent) { onHint?(nil, self) }
}

/// Painel lateral que aparece ao passar o mouse: um botão por monitor, o botão do modo controle e o menu.
final class MonitorPanel: NSView {
    static let gold = NSColor(calibratedRed: 0.91, green: 0.71, blue: 0.28, alpha: 1)

    var onSelect: ((CGDirectDisplayID) -> Void)?
    var onToggleControl: (() -> Void)?
    var onMenu: ((NSView) -> Void)?
    var onHint: ((String?, NSView) -> Void)?

    private var displayButtons: [HoverButton] = []
    private let controlButton = HoverButton()
    private let menuButton = HoverButton()
    private var interactive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        layer?.cornerRadius = 8

        setUp(controlButton, symbols: ["cursorarrow.click.2", "cursorarrow.click", "hand.tap"])
        controlButton.action = #selector(controlPressed)
        setUp(menuButton, symbols: ["ellipsis.circle", "ellipsis"])
        menuButton.action = #selector(menuPressed)
        menuButton.hint = "Mais opções"
        addSubview(controlButton)
        addSubview(menuButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // O fundo do painel não repassa cliques nem arrasta a janela.
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }

    private func setUp(_ button: HoverButton, symbols: [String]) {
        button.isBordered = false
        button.title = ""
        button.wantsLayer = true
        button.target = self
        button.imagePosition = .imageOnly
        button.image = symbols.lazy.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }.first
        button.contentTintColor = .white
        button.onHint = { [weak self] text, view in self?.onHint?(text, view) }
    }

    func update(displays: [DisplayInfo], current: UInt32?, interactive: Bool) {
        self.interactive = interactive
        if displayButtons.count != displays.count {
            displayButtons.forEach { $0.removeFromSuperview() }
            displayButtons = displays.map { _ in
                let b = HoverButton()
                b.isBordered = false
                b.wantsLayer = true
                b.target = self
                b.action = #selector(displayPressed(_:))
                b.onHint = { [weak self] text, view in self?.onHint?(text, view) }
                addSubview(b)
                return b
            }
        }
        for (button, display) in zip(displayButtons, displays) {
            let selected = display.id == current
            button.displayID = display.id
            button.hint = selected ? "\(display.label) (mostrando)" : display.label
            button.layer?.backgroundColor = (selected ? Self.gold : NSColor.white.withAlphaComponent(0.16)).cgColor
            button.setAccessibilityLabel(display.label)
            button.attributedTitle = NSAttributedString(string: "\(display.number)", attributes: [
                .foregroundColor: selected ? NSColor.black : NSColor.white,
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
            ])
        }
        controlButton.hint = interactive
            ? "Controle ligado: clique para desligar"
            : "Ligar o controle (clicar pela miniatura)"
        controlButton.contentTintColor = interactive ? .black : .white
        controlButton.layer?.backgroundColor = (interactive ? Self.gold : NSColor.white.withAlphaComponent(0.16)).cgColor
        menuButton.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        needsLayout = true
    }

    /// Posiciona os botões (de cima para baixo) e devolve o tamanho do painel.
    @discardableResult
    func arrange(maxHeight: CGFloat) -> NSSize {
        let all: [NSView] = displayButtons + [controlButton, menuButton]
        let pad: CGFloat = 4, gap: CGFloat = 4, separator: CGFloat = 6
        let n = CGFloat(all.count)
        func height(_ s: CGFloat) -> CGFloat { pad * 2 + n * s + (n - 1) * gap + separator }
        var s: CGFloat = 26
        while s > 14 && height(s) > maxHeight { s -= 1 }
        var y = height(s) - pad - s
        for (i, view) in all.enumerated() {
            if i == displayButtons.count { y -= separator }
            view.frame = NSRect(x: pad, y: y, width: s, height: s)
            view.layer?.cornerRadius = s / 4
            y -= s + gap
        }
        let font = NSFont.systemFont(ofSize: max(9, s * 0.48), weight: .bold)
        for button in displayButtons {
            let title = NSMutableAttributedString(attributedString: button.attributedTitle)
            title.addAttribute(.font, value: font, range: NSRange(location: 0, length: title.length))
            button.attributedTitle = title
        }
        return NSSize(width: s + pad * 2, height: height(s))
    }

    @objc private func displayPressed(_ sender: HoverButton) { onSelect?(sender.displayID) }
    @objc private func controlPressed() { onToggleControl?() }
    @objc private func menuPressed() { onMenu?(menuButton) }
}
