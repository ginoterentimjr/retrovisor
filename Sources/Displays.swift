import Cocoa

/// Uma tela (monitor) conectada ao Mac, numerada da esquerda para a direita.
struct DisplayInfo {
    let id: CGDirectDisplayID
    let number: Int
    let name: String
    let frame: NSRect
    let scale: CGFloat

    var label: String { "Tela \(number) — \(name)" }
    var shortLabel: String { "Tela \(number)" }
    var aspect: CGFloat { frame.height > 0 ? frame.width / frame.height : 16.0 / 9.0 }
}

enum Displays {
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        return CGDirectDisplayID(number.uint32Value)
    }

    /// Telas ordenadas da esquerda para a direita (e de cima para baixo em caso de empate).
    static func all() -> [DisplayInfo] {
        let screens = NSScreen.screens.sorted { a, b in
            if abs(a.frame.minX - b.frame.minX) > 1 { return a.frame.minX < b.frame.minX }
            return a.frame.maxY > b.frame.maxY
        }
        var result: [DisplayInfo] = []
        for screen in screens {
            guard let id = displayID(of: screen) else { continue }
            result.append(DisplayInfo(id: id,
                                      number: result.count + 1,
                                      name: screen.localizedName,
                                      frame: screen.frame,
                                      scale: screen.backingScaleFactor))
        }
        return result
    }

    static func info(for id: CGDirectDisplayID) -> DisplayInfo? {
        all().first { $0.id == id }
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { displayID(of: $0) == id }
    }

    /// Tela onde está o ponteiro do mouse.
    static func screenUnderMouse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }
}

/// Mostra um número grande no centro de cada tela, para saber qual é qual.
@MainActor
final class ScreenIdentifier {
    private var windows: [NSWindow] = []
    private var generation = 0

    func show() {
        hide()
        generation += 1
        let current = generation
        for display in Displays.all() {
            guard let screen = Displays.screen(for: display.id) else { continue }
            let size = NSSize(width: 420, height: 270)
            let rect = NSRect(x: screen.frame.midX - size.width / 2,
                              y: screen.frame.midY - size.height / 2,
                              width: size.width, height: size.height)
            let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .screenSaver
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

            let box = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            box.material = .hudWindow
            box.state = .active
            box.appearance = NSAppearance(named: .vibrantDark)
            box.wantsLayer = true
            box.layer?.cornerRadius = 28
            box.layer?.masksToBounds = true

            let big = NSTextField(labelWithString: "\(display.number)")
            big.font = .systemFont(ofSize: 150, weight: .bold)
            big.textColor = .white
            big.alignment = .center
            big.frame = NSRect(x: 0, y: 66, width: size.width, height: 190)

            let small = NSTextField(labelWithString: display.name)
            small.font = .systemFont(ofSize: 22, weight: .medium)
            small.textColor = .white
            small.alignment = .center
            small.lineBreakMode = .byTruncatingTail
            small.frame = NSRect(x: 16, y: 26, width: size.width - 32, height: 32)

            box.addSubview(big)
            box.addSubview(small)
            window.contentView = box
            window.setFrame(rect, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.generation == current else { return }
            self.hide()
        }
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}
