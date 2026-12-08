import Cocoa
import ScreenCaptureKit
import CoreMedia
import CoreVideo

/// Preferências de uma miniatura, salvas entre uma abertura e outra do app.
struct MirrorSettings: Codable {
    var displayID: UInt32?
    var frame: String?
    var fps: Int = 15
    var showCursor: Bool = true
    var opacity: Double = 1.0
    var alwaysOnTop: Bool = true
    var hideFromSharing: Bool = true
    /// Modo controle: cliques, arrastes e rolagem na miniatura vão para a tela original.
    var interactive: Bool = false

    init() {}

    // Leitura tolerante: campos que não existiam em versões antigas usam o valor padrão.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayID = try c.decodeIfPresent(UInt32.self, forKey: .displayID)
        frame = try c.decodeIfPresent(String.self, forKey: .frame)
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? 15
        showCursor = try c.decodeIfPresent(Bool.self, forKey: .showCursor) ?? true
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? true
        hideFromSharing = try c.decodeIfPresent(Bool.self, forKey: .hideFromSharing) ?? true
        interactive = try c.decodeIfPresent(Bool.self, forKey: .interactive) ?? false
    }
}

// MARK: - Vista da miniatura

final class MirrorView: NSView {
    /// Camada onde aparece a imagem da outra tela (vista "layer-hosting").
    let screenView = NSView()
    private let screenLayer = CALayer()
    let badge = NSTextField(labelWithString: "")
    private let message = NSTextField(wrappingLabelWithString: "")
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private var buttonHandler: (() -> Void)?
    private let secondButton = NSButton(title: "", target: nil, action: nil)
    private var secondHandler: (() -> Void)?
    private var tracking: NSTrackingArea?

    var onDoubleClick: (() -> Void)?
    var onNumberKey: ((Int) -> Void)?
    var onHover: ((Bool) -> Void)?

    /// Modo controle: os gestos são repassados para a tela original.
    var interactive = false {
        didSet {
            layer?.borderWidth = interactive ? 2 : 0
            layer?.borderColor = NSColor(calibratedRed: 0.91, green: 0.71, blue: 0.28, alpha: 1).cgColor
        }
    }
    var onRemoteClick: ((NSPoint, CGMouseButton, Int) -> Void)?
    var onRemoteDrag: ((NSPoint, NSPoint) -> Void)?
    var onRemoteScroll: ((NSPoint, NSEvent) -> Void)?
    private var remoteDown: NSPoint?
    let panel = MonitorPanel()
    private let hint = NSTextField(labelWithString: "")
    /// Faixa no alto da miniatura que continua servindo para arrastar a janela.
    private let dragStrip: CGFloat = 22

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        screenLayer.contentsGravity = .resizeAspect
        screenLayer.backgroundColor = NSColor.black.cgColor
        screenLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        screenView.layer = screenLayer
        screenView.wantsLayer = true
        screenView.frame = bounds
        screenView.autoresizingMask = [.width, .height]
        addSubview(screenView)

        badge.font = .systemFont(ofSize: 11, weight: .semibold)
        badge.textColor = .white
        badge.drawsBackground = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        badge.isBezeled = false
        badge.alphaValue = 0
        addSubview(badge)

        message.textColor = NSColor(white: 0.88, alpha: 1)
        message.font = .systemFont(ofSize: 12)
        message.alignment = .center
        message.isHidden = true
        addSubview(message)

        actionButton.bezelStyle = .rounded
        actionButton.isHidden = true
        actionButton.target = self
        actionButton.action = #selector(buttonPressed)
        addSubview(actionButton)

        secondButton.bezelStyle = .rounded
        secondButton.isHidden = true
        secondButton.target = self
        secondButton.action = #selector(secondPressed)
        addSubview(secondButton)

        panel.isHidden = true
        addSubview(panel)
        hint.font = .systemFont(ofSize: 11, weight: .semibold)
        hint.textColor = .white
        hint.drawsBackground = true
        hint.backgroundColor = NSColor.black.withAlphaComponent(0.8)
        hint.isBezeled = false
        hint.isHidden = true
        addSubview(hint)
        panel.onHint = { [weak self] text, view in self?.showHint(text, for: view) }
    }

    func setPanelVisible(_ visible: Bool) {
        panel.isHidden = !visible
        if !visible { hint.isHidden = true }
    }

    private func showHint(_ text: String?, for view: NSView) {
        guard let text, !panel.isHidden else { hint.isHidden = true; return }
        hint.stringValue = "  \(text)  "
        hint.sizeToFit()
        let center = convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), from: view)
        var y = center.y - hint.frame.height / 2
        y = min(max(y, 4), bounds.height - hint.frame.height - 4)
        hint.frame.origin = NSPoint(x: panel.frame.maxX + 6, y: y)
        hint.isHidden = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não usado") }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screenView.frame = bounds
        screenLayer.frame = screenView.bounds
        CATransaction.commit()

        badge.sizeToFit()
        badge.frame.origin = NSPoint(x: max(bounds.width - badge.frame.width - 8, 8), y: 8)

        let panelSize = panel.arrange(maxHeight: bounds.height - 12)
        panel.frame = NSRect(x: 6, y: (bounds.height - panelSize.height) / 2,
                             width: panelSize.width, height: panelSize.height)

        let width = max(bounds.width - 32, 60)
        let textSize = message.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude))
        actionButton.sizeToFit()
        secondButton.sizeToFit()
        let buttonHeight = actionButton.isHidden ? 0 : actionButton.frame.height + 10
        var y = (bounds.height - textSize.height - buttonHeight) / 2
        if !actionButton.isHidden {
            if secondButton.isHidden {
                actionButton.frame.origin = NSPoint(x: (bounds.width - actionButton.frame.width) / 2, y: y)
            } else {
                let total = actionButton.frame.width + 8 + secondButton.frame.width
                let x0 = (bounds.width - total) / 2
                actionButton.frame.origin = NSPoint(x: x0, y: y)
                secondButton.frame.origin = NSPoint(x: x0 + actionButton.frame.width + 8, y: y)
            }
            y += buttonHeight
        }
        message.frame = NSRect(x: (bounds.width - width) / 2, y: y, width: width, height: textSize.height)
    }

    func show(surface: IOSurfaceRef) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        screenLayer.contents = surface
        CATransaction.commit()
    }

    func clearImage() {
        screenLayer.contents = nil
    }

    func showMessage(_ text: String, button: String? = nil, handler: (() -> Void)? = nil,
                     second: String? = nil, secondAction: (() -> Void)? = nil) {
        message.stringValue = text
        message.isHidden = false
        if let second {
            secondButton.title = second
            secondButton.isHidden = false
            secondHandler = secondAction
        } else {
            secondButton.isHidden = true
            secondHandler = nil
        }
        if let button {
            actionButton.title = button
            actionButton.isHidden = false
            buttonHandler = handler
        } else {
            actionButton.isHidden = true
            buttonHandler = nil
        }
        needsLayout = true
    }

    func hideMessage() {
        message.isHidden = true
        actionButton.isHidden = true
        buttonHandler = nil
        secondButton.isHidden = true
        secondHandler = nil
    }

    @objc private func buttonPressed() { buttonHandler?() }
    @objc private func secondPressed() { secondHandler?() }

    override func mouseDown(with event: NSEvent) {
        // ⌃ clique sempre abre o menu do Retrovisor.
        if event.modifierFlags.contains(.control), let menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        if interactive, !event.modifierFlags.contains(.command), p.y < bounds.height - dragStrip {
            remoteDown = p
            return
        }
        remoteDown = nil
        if event.clickCount == 2 && !interactive {
            onDoubleClick?()
        } else {
            window?.performDrag(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = remoteDown else { return super.mouseUp(with: event) }
        remoteDown = nil
        let end = convert(event.locationInWindow, from: nil)
        if hypot(end.x - start.x, end.y - start.y) > 4 {
            onRemoteDrag?(start, end)
        } else {
            onRemoteClick?(start, .left, event.clickCount)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if interactive && !event.modifierFlags.contains(.option) { return }
        super.rightMouseDown(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        if interactive && !event.modifierFlags.contains(.option) {
            onRemoteClick?(convert(event.locationInWindow, from: nil), .right, 1)
            return
        }
        super.rightMouseUp(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if interactive {
            onRemoteScroll?(convert(event.locationInWindow, from: nil), event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    override func keyDown(with event: NSEvent) {
        if let chars = event.charactersIgnoringModifiers,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let n = Int(chars), (1...9).contains(n) {
            onNumberKey?(n)
        } else {
            super.keyDown(with: event)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

// MARK: - Controlador de uma miniatura

@MainActor
final class MirrorController: NSObject, NSWindowDelegate, NSMenuDelegate, SCStreamOutput, SCStreamDelegate {
    let window: NSWindow
    let mirrorView: MirrorView
    private(set) var settings: MirrorSettings
    private var stream: SCStream?
    private var currentDisplay: SCDisplay?
    private var startToken = 0
    private let frameQueue = DispatchQueue(label: "br.com.ginoterentim.retrovisor.frames", qos: .userInteractive)

    var onClose: ((MirrorController) -> Void)?
    var onChange: (() -> Void)?

    init(settings: MirrorSettings) {
        self.settings = settings
        mirrorView = MirrorView(frame: NSRect(x: 0, y: 0, width: 480, height: 270))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 270),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()

        window.title = "Retrovisor"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.minSize = NSSize(width: 160, height: 90)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = mirrorView
        window.delegate = self

        let menu = NSMenu()
        menu.delegate = self
        mirrorView.menu = menu
        mirrorView.onDoubleClick = { [weak self] in self?.nextDisplay() }
        mirrorView.onNumberKey = { [weak self] n in self?.selectDisplay(number: n) }
        mirrorView.onHover = { [weak self] inside in self?.setHover(inside) }
        mirrorView.onRemoteClick = { [weak self] p, button, clicks in self?.remoteClick(at: p, button: button, clicks: clicks) }
        mirrorView.onRemoteDrag = { [weak self] a, b in self?.remoteDrag(from: a, to: b) }
        mirrorView.onRemoteScroll = { [weak self] p, event in self?.remoteScroll(at: p, event: event) }
        mirrorView.interactive = settings.interactive
        mirrorView.panel.onSelect = { [weak self] id in self?.selectDisplay(id: id) }
        mirrorView.panel.onToggleControl = { [weak self] in self?.toggleInteractive() }
        mirrorView.panel.onMenu = { [weak self] button in
            guard let menu = self?.mirrorView.menu else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX + 4, y: button.bounds.maxY), in: button)
        }

        placeWindow()
        if self.settings.displayID == nil || Displays.info(for: self.settings.displayID!) == nil {
            self.settings.displayID = defaultDisplay()
        }
        applyWindowSettings()
        applyAspect(resize: settings.frame == nil)
        setHover(false)
        updateBadge()
    }

    // MARK: Posição e aparência

    private func placeWindow() {
        if let saved = settings.frame {
            let rect = NSRectFromString(saved)
            if rect.width > 50, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                window.setFrame(rect, display: false)
                return
            }
        }
        // Primeira vez: canto superior direito da tela onde está o mouse, com 1/4 da largura.
        let screen = Displays.screenUnderMouse() ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = max(visible.width / 4, 240)
        let height = width * 9 / 16
        let rect = NSRect(x: visible.maxX - width - 20, y: visible.maxY - height - 20, width: width, height: height)
        window.setFrame(rect, display: false)
    }

    /// Escolhe uma tela diferente daquela em que a miniatura está.
    private func defaultDisplay() -> UInt32? {
        let all = Displays.all()
        let here = window.screen.flatMap { Displays.displayID(of: $0) }
        return (all.first { $0.id != here } ?? all.first)?.id
    }

    private func applyWindowSettings() {
        window.level = settings.alwaysOnTop ? .floating : .normal
        window.alphaValue = CGFloat(settings.opacity)
        window.sharingType = settings.hideFromSharing ? .none : .readOnly
    }

    private func applyAspect(resize: Bool) {
        guard let id = settings.displayID, let info = Displays.info(for: id) else { return }
        window.contentAspectRatio = NSSize(width: info.frame.width, height: info.frame.height)
        if resize || abs(currentAspect - info.aspect) > 0.01 {
            resizeKeepingTopLeft(contentWidth: mirrorView.bounds.width, aspect: info.aspect)
        }
    }

    private var currentAspect: CGFloat {
        let b = mirrorView.bounds
        return b.height > 0 ? b.width / b.height : 16.0 / 9.0
    }

    private func resizeKeepingTopLeft(contentWidth: CGFloat, aspect: CGFloat, animate: Bool = false) {
        let size = NSSize(width: contentWidth, height: contentWidth / aspect)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        let old = window.frame
        frame.origin = NSPoint(x: old.minX, y: old.maxY - frame.height)
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if frame.maxX > visible.maxX { frame.origin.x = visible.maxX - frame.width }
            if frame.minX < visible.minX { frame.origin.x = visible.minX }
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        }
        window.setFrame(frame, display: true, animate: animate)
    }

    private func setHover(_ inside: Bool) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = !inside
        }
        if inside { refreshPanel() }
        mirrorView.setPanelVisible(inside)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            mirrorView.badge.animator().alphaValue = inside ? 1 : 0
        }
    }

    private func refreshPanel() {
        mirrorView.panel.update(displays: Displays.all(), current: settings.displayID, interactive: settings.interactive)
        mirrorView.needsLayout = true
    }

    private func updateBadge() {
        if let id = settings.displayID, let info = Displays.info(for: id) {
            mirrorView.badge.stringValue = settings.interactive
                ? "  \(info.label) · controle ligado  "
                : "  \(info.label)  "
            window.title = "Retrovisor — \(info.label)"
        } else {
            mirrorView.badge.stringValue = "  Nenhuma tela  "
        }
        refreshPanel()
    }

    var menuTitle: String {
        if let id = settings.displayID, let info = Displays.info(for: id) { return "Miniatura mostrando a \(info.label)" }
        return "Miniatura sem tela escolhida"
    }

    func show() {
        window.orderFrontRegardless()
        startCapture()
    }

    func snapshotSettings() -> MirrorSettings {
        var s = settings
        s.frame = NSStringFromRect(window.frame)
        return s
    }

    // MARK: Captura da tela

    func startCapture() {
        startToken += 1
        let token = startToken
        stopStream()
        updateBadge()

        guard let id = settings.displayID else {
            mirrorView.clearImage()
            mirrorView.showMessage("Clique com o botão direito aqui para escolher qual tela mostrar.")
            return
        }
        mirrorView.hideMessage()

        Task { @MainActor [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let self, token == self.startToken else { return }
                guard let display = content.displays.first(where: { $0.displayID == id }) else {
                    self.mirrorView.clearImage()
                    self.mirrorView.showMessage("A tela escolhida não está conectada agora.\nClique com o botão direito para escolher outra.")
                    return
                }
                // Não mostra as próprias miniaturas (evita o efeito "espelho dentro do espelho").
                let myPID = ProcessInfo.processInfo.processIdentifier
                let mine = content.applications.filter { $0.processID == myPID }
                let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
                let config = self.makeConfiguration(for: display)
                let newStream = SCStream(filter: filter, configuration: config, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.frameQueue)
                try await newStream.startCapture()
                if token == self.startToken {
                    self.stream = newStream
                    self.currentDisplay = display
                } else {
                    try? await newStream.stopCapture()
                }
            } catch {
                guard let self, token == self.startToken else { return }
                self.handle(error: error)
            }
        }
    }

    func stopStream() {
        if let old = stream {
            stream = nil
            Task { try? await old.stopCapture() }
        }
        currentDisplay = nil
    }

    private func makeConfiguration(for display: SCDisplay) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let sourceScale = Displays.screen(for: display.displayID)?.backingScaleFactor ?? 1
        let sourceWidth = CGFloat(display.width) * sourceScale
        let sourceHeight = CGFloat(display.height) * sourceScale
        let aspect = sourceHeight > 0 ? sourceWidth / sourceHeight : 16.0 / 9.0
        // Captura no tamanho da miniatura (em pixels), sem passar do tamanho real da tela.
        let viewScale = window.backingScaleFactor
        var width = max(mirrorView.bounds.width * viewScale, mirrorView.bounds.height * viewScale * aspect)
        width = min(max(width, 640), sourceWidth)
        config.width = Int(width.rounded())
        config.height = Int((width / aspect).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(settings.fps, 1)))
        config.showsCursor = settings.showCursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 5
        return config
    }

    private func refreshConfiguration() {
        guard let stream, let display = currentDisplay else { return }
        let config = makeConfiguration(for: display)
        stream.updateConfiguration(config) { _ in }
    }

    private func handle(error: Error) {
        stopStream()
        mirrorView.clearImage()
        let declined = (error as? SCStreamError)?.code == .userDeclined
        if declined || !CGPreflightScreenCaptureAccess() {
            showPermissionMessage()
            return
        }
        mirrorView.showMessage("Não foi possível mostrar a tela.\n\(error.localizedDescription)",
                               button: "Tentar de novo", handler: { [weak self] in self?.startCapture() },
                               second: "Reabrir o Retrovisor", secondAction: { AppDelegate.relaunch() })
    }

    private func showPermissionMessage() {
        mirrorView.clearImage()
        let text = "O macOS ainda não liberou a Gravação de Tela para o Retrovisor.\n"
            + "1. Em Ajustes › Privacidade e Segurança › Gravação de Tela, ative o Retrovisor. "
            + "Se já estiver ativo, remova-o com o botão \"–\" e ative de novo.\n"
            + "2. Clique em \"Reabrir o Retrovisor\": a permissão só vale depois que o app é aberto de novo."
        mirrorView.showMessage(text,
                               button: "Abrir Ajustes", handler: { AppDelegate.openScreenRecordingSettings() },
                               second: "Reabrir o Retrovisor", secondAction: { AppDelegate.relaunch() })
    }

    // SCStreamOutput — chega numa fila própria, a imagem é mostrada na fila principal.
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer) else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus),
              status == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue()
        else { return }
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.mirrorView.show(surface: surface)
        }
    }

    // SCStreamDelegate
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.stream = nil
            self.handle(error: error)
        }
    }

    // MARK: Modo controle

    /// Converte um ponto da miniatura para o ponto real na tela espelhada (coordenadas globais).
    private func targetPoint(for p: NSPoint) -> CGPoint? {
        guard let id = settings.displayID, Displays.info(for: id) != nil else { return nil }
        let display = CGDisplayBounds(id)
        let view = mirrorView.bounds
        guard display.width > 0, display.height > 0, view.width > 0, view.height > 0 else { return nil }
        let aspect = display.width / display.height
        var image = view
        if view.width / view.height > aspect {
            let w = view.height * aspect
            image = NSRect(x: (view.width - w) / 2, y: 0, width: w, height: view.height)
        } else {
            let h = view.width / aspect
            image = NSRect(x: 0, y: (view.height - h) / 2, width: view.width, height: h)
        }
        guard image.contains(p) else { return nil }
        let u = (p.x - image.minX) / image.width
        let v = (image.maxY - p.y) / image.height
        return CGPoint(x: display.minX + u * display.width, y: display.minY + v * display.height)
    }

    private func ensureTrusted() -> Bool {
        if RemoteInput.isTrusted { return true }
        RemoteInput.requestTrust()
        mirrorView.showMessage("Para clicar pela miniatura, o Retrovisor precisa de permissão de Acessibilidade.\nEm Ajustes do Sistema › Privacidade e Segurança › Acessibilidade, ative o Retrovisor.",
                               button: "Abrir Ajustes", handler: { [weak self] in
            RemoteInput.openAccessibilitySettings()
            self?.mirrorView.hideMessage()
        })
        return false
    }

    private func remoteClick(at p: NSPoint, button: CGMouseButton, clicks: Int) {
        guard ensureTrusted(), let target = targetPoint(for: p) else { return }
        RemoteInput.click(at: target, button: button, clicks: clicks)
    }

    private func remoteDrag(from a: NSPoint, to b: NSPoint) {
        guard ensureTrusted(), let start = targetPoint(for: a), let end = targetPoint(for: b) else { return }
        RemoteInput.drag(from: start, to: end)
    }

    private func remoteScroll(at p: NSPoint, event: NSEvent) {
        guard RemoteInput.isTrusted, let target = targetPoint(for: p) else { return }
        RemoteInput.scroll(at: target, event: event)
    }

    @objc private func toggleInteractive() {
        settings.interactive.toggle()
        mirrorView.interactive = settings.interactive
        updateBadge()
        if settings.interactive { _ = ensureTrusted() } else { mirrorView.hideMessage() }
        onChange?()
    }

    func setInteractive(_ on: Bool) {
        if settings.interactive != on { toggleInteractive() }
    }

    var isInteractive: Bool { settings.interactive }

    // MARK: Troca de tela

    func selectDisplay(id: CGDirectDisplayID) {
        settings.displayID = id
        applyAspect(resize: false)
        startCapture()
        onChange?()
    }

    func selectDisplay(number: Int) {
        if let info = Displays.all().first(where: { $0.number == number }) {
            selectDisplay(id: info.id)
        }
    }

    func nextDisplay() {
        let all = Displays.all()
        guard !all.isEmpty else { return }
        let index = all.firstIndex { $0.id == settings.displayID } ?? -1
        selectDisplay(id: all[(index + 1) % all.count].id)
    }

    func displaysChanged() {
        if let id = settings.displayID, Displays.info(for: id) != nil {
            applyAspect(resize: false)
        }
        startCapture()
    }

    // MARK: Menu do botão direito

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "Mostrar nesta miniatura", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for info in Displays.all() {
            let item = NSMenuItem(title: info.label, action: #selector(chooseDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: info.id)
            item.state = info.id == settings.displayID ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(toggle("Controlar a tela por aqui (cliques vão para a tela original)", settings.interactive, #selector(toggleInteractive)))
        menu.addItem(toggle("Sempre na frente", settings.alwaysOnTop, #selector(toggleOnTop)))
        menu.addItem(toggle("Mostrar o cursor do mouse", settings.showCursor, #selector(toggleCursor)))
        menu.addItem(toggle("Esconder ao compartilhar a tela", settings.hideFromSharing, #selector(toggleSharing)))

        menu.addItem(submenu("Tamanho", [
            ("Pequena (1/6 da tela)", NSNumber(value: 1.0 / 6.0)),
            ("Média (1/4 da tela)", NSNumber(value: 0.25)),
            ("Grande (1/3 da tela)", NSNumber(value: 1.0 / 3.0)),
            ("Metade da tela", NSNumber(value: 0.5)),
        ], selected: nil, action: #selector(chooseSize(_:))))

        menu.addItem(submenu("Fluidez", [
            ("Econômica (5 quadros/s)", NSNumber(value: 5)),
            ("Normal (15 quadros/s)", NSNumber(value: 15)),
            ("Suave (30 quadros/s)", NSNumber(value: 30)),
            ("Máxima (60 quadros/s)", NSNumber(value: 60)),
        ], selected: NSNumber(value: settings.fps), action: #selector(chooseFPS(_:))))

        menu.addItem(submenu("Opacidade", [
            ("100%", NSNumber(value: 1.0)),
            ("85%", NSNumber(value: 0.85)),
            ("70%", NSNumber(value: 0.7)),
            ("50%", NSNumber(value: 0.5)),
        ], selected: NSNumber(value: settings.opacity), action: #selector(chooseOpacity(_:))))

        menu.addItem(.separator())
        let identify = NSMenuItem(title: "Identificar as telas", action: #selector(AppDelegate.identifyScreens(_:)), keyEquivalent: "")
        identify.target = NSApp.delegate
        menu.addItem(identify)
        let newOne = NSMenuItem(title: "Nova miniatura", action: #selector(AppDelegate.newMirror(_:)), keyEquivalent: "")
        newOne.target = NSApp.delegate
        menu.addItem(newOne)
        let close = NSMenuItem(title: "Fechar esta miniatura", action: #selector(closeMirror), keyEquivalent: "")
        close.target = self
        menu.addItem(close)
    }

    private func toggle(_ title: String, _ on: Bool, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    private func submenu(_ title: String, _ options: [(String, NSNumber)], selected: NSNumber?, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        for (label, value) in options {
            let item = NSMenuItem(title: label, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            if let selected, abs(selected.doubleValue - value.doubleValue) < 0.001 { item.state = .on }
            sub.addItem(item)
        }
        parent.submenu = sub
        return parent
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let n = sender.representedObject as? NSNumber else { return }
        selectDisplay(id: CGDirectDisplayID(n.uint32Value))
    }

    @objc private func toggleOnTop() {
        settings.alwaysOnTop.toggle()
        applyWindowSettings()
        onChange?()
    }

    @objc private func toggleCursor() {
        settings.showCursor.toggle()
        refreshConfiguration()
        onChange?()
    }

    @objc private func toggleSharing() {
        settings.hideFromSharing.toggle()
        applyWindowSettings()
        onChange?()
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let fraction = sender.representedObject as? NSNumber,
              let screen = window.screen ?? NSScreen.main else { return }
        let width = screen.visibleFrame.width * CGFloat(fraction.doubleValue)
        let aspect = settings.displayID.flatMap { Displays.info(for: $0)?.aspect } ?? currentAspect
        resizeKeepingTopLeft(contentWidth: width, aspect: aspect, animate: true)
        refreshConfiguration()
        onChange?()
    }

    @objc private func chooseFPS(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? NSNumber else { return }
        settings.fps = value.intValue
        refreshConfiguration()
        onChange?()
    }

    @objc private func chooseOpacity(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? NSNumber else { return }
        settings.opacity = value.doubleValue
        applyWindowSettings()
        onChange?()
    }

    @objc private func closeMirror() {
        window.performClose(nil)
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        stopStream()
        onClose?(self)
    }

    func windowDidMove(_ notification: Notification) { onChange?() }
    func windowDidResize(_ notification: Notification) { onChange?() }
    func windowDidEndLiveResize(_ notification: Notification) { refreshConfiguration() }
    func windowDidChangeBackingProperties(_ notification: Notification) { refreshConfiguration() }
}
