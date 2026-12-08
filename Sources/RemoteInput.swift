import Cocoa
import ApplicationServices

/// Envia cliques, arrastes e rolagem para um ponto de outra tela e devolve o cursor ao lugar.
/// Precisa da permissão de Acessibilidade (Ajustes › Privacidade e Segurança › Acessibilidade).
@MainActor
enum RemoteInput {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Abre o pedido de permissão de Acessibilidade do macOS.
    static func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Posição atual do cursor, em coordenadas globais (origem no alto à esquerda).
    static func cursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    static func click(at point: CGPoint, button: CGMouseButton, clicks: Int) {
        let back = cursorLocation()
        let down: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
        let up: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
        post(.mouseMoved, at: point, button: .left, clicks: 0)
        post(down, at: point, button: button, clicks: clicks)
        post(up, at: point, button: button, clicks: clicks)
        // O menu de botão direito do app de destino precisa do cursor por perto: não volta nesse caso.
        guard button == .left else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            warp(to: back)
        }
    }

    static func drag(from start: CGPoint, to end: CGPoint) {
        let back = cursorLocation()
        DispatchQueue.global(qos: .userInteractive).async {
            post(.mouseMoved, at: start, button: .left, clicks: 0)
            post(.leftMouseDown, at: start, button: .left, clicks: 1)
            usleep(40_000)
            let steps = 24
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let p = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
                post(.leftMouseDragged, at: p, button: .left, clicks: 1)
                usleep(10_000)
            }
            post(.leftMouseUp, at: end, button: .left, clicks: 1)
            usleep(50_000)
            warp(to: back)
        }
    }

    private static var scrollReturn: CGPoint?
    private static var scrollWork: DispatchWorkItem?

    static func scroll(at point: CGPoint, event: NSEvent) {
        var dy = event.scrollingDeltaY
        var dx = event.scrollingDeltaX
        if !event.hasPreciseScrollingDeltas { dy *= 10; dx *= 10 }
        guard dx != 0 || dy != 0 else { return }
        if scrollReturn == nil { scrollReturn = cursorLocation() }
        // A rolagem vai para a janela que está debaixo do cursor: leva o cursor até lá…
        CGWarpMouseCursorPosition(point)
        if let e = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .hidSystemState),
                           units: .pixel, wheelCount: 2,
                           wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0) {
            e.location = point
            e.post(tap: .cghidEventTap)
        }
        // …e traz de volta quando a rolagem para.
        scrollWork?.cancel()
        let work = DispatchWorkItem {
            if let back = scrollReturn { warp(to: back) }
            scrollReturn = nil
        }
        scrollWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    nonisolated private static func post(_ type: CGEventType, at point: CGPoint, button: CGMouseButton, clicks: Int) {
        guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState),
                                  mouseType: type, mouseCursorPosition: point, mouseButton: button) else { return }
        if clicks > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        event.post(tap: .cghidEventTap)
    }

    nonisolated private static func warp(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}
