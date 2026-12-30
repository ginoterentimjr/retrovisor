import Cocoa
import ServiceManagement

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Referência forte: NSApplication.delegate é fraca.
    private static var shared: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        shared = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private var statusItem: NSStatusItem!
    private var controllers: [MirrorController] = []
    private let identifier = ScreenIdentifier()
    private var screenChangeWork: DispatchWorkItem?
    private var saveWork: DispatchWorkItem?
    private var terminating = false
    private let atualizador = Atualizador()
    private var reabrindo = false

    private static let storeKey = "miniaturas"

    // MARK: Ciclo de vida

    func applicationDidFinishLaunching(_ notification: Notification) {
        if atualizador.aoAbrir() {
            reabrindo = true
            NSApp.terminate(nil)
            return
        }
        buildMainMenu()
        buildStatusItem()

        if !CGPreflightScreenCaptureAccess() {
            // Abre o pedido de permissão do macOS (só aparece na primeira vez).
            CGRequestScreenCaptureAccess()
        }

        let saved = loadSettings()
        if saved.isEmpty {
            open(settings: MirrorSettings())
        } else {
            saved.forEach { open(settings: $0) }
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        atualizador.emUso = { [weak self] in self?.controllers.isEmpty == false }
        atualizador.iniciar()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if controllers.isEmpty { open(settings: MirrorSettings()) }
        controllers.forEach { $0.window.orderFrontRegardless() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        terminating = true
        guard !reabrindo else { return } // nada foi aberto: as miniaturas salvas continuam como estavam
        saveNow()
        atualizador.aoSair()
    }

    // MARK: Miniaturas

    private func open(settings: MirrorSettings) {
        let controller = MirrorController(settings: settings)
        controller.onClose = { [weak self] closed in
            guard let self, !self.terminating else { return }
            self.controllers.removeAll { $0 === closed }
            self.scheduleSave()
        }
        controller.onChange = { [weak self] in self?.scheduleSave() }
        controllers.append(controller)
        controller.show()
        scheduleSave()
    }

    @objc func newMirror(_ sender: Any?) {
        open(settings: MirrorSettings())
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func identifyScreens(_ sender: Any?) {
        identifier.show()
    }

    @objc private func bringToFront(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, controllers.indices.contains(index) else { return }
        let window = controllers[index].window
        window.deminiaturize(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKey()
    }

    @objc private func screensChanged() {
        // Monitores ligados/desligados ou resolução alterada: espera assentar e reinicia as capturas.
        screenChangeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.controllers.forEach { $0.displaysChanged() }
        }
        screenChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    // MARK: Salvar e carregar

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func saveNow() {
        let all = controllers.map { $0.snapshotSettings() }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: Self.storeKey)
        }
    }

    private func loadSettings() -> [MirrorSettings] {
        guard let data = UserDefaults.standard.data(forKey: Self.storeKey),
              let list = try? JSONDecoder().decode([MirrorSettings].self, from: data) else { return [] }
        return list
    }

    // MARK: Menus

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "rectangle.inset.topright.filled", accessibilityDescription: "Retrovisor")
                ?? NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Retrovisor")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Retrovisor"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, "Nova miniatura", #selector(newMirror(_:)), key: "n")
        add(menu, "Identificar as telas", #selector(identifyScreens(_:)), key: "i")

        if !controllers.isEmpty {
            menu.addItem(.separator())
            for (index, controller) in controllers.enumerated() {
                let item = NSMenuItem(title: controller.menuTitle, action: #selector(bringToFront(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = index
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let login = NSMenuItem(title: "Abrir ao iniciar o Mac", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        add(menu, "Permissão de Gravação de Tela…", #selector(openPermission), key: "")
        add(menu, "Reabrir o Retrovisor", #selector(relaunchApp), key: "r")
        add(menu, "Como usar", #selector(showHelp), key: "")
        menu.addItem(.separator())
        if let nova = atualizador.pronta {
            add(menu, "Instalar a versão \(nova) agora", #selector(installUpdate), key: "")
        } else {
            add(menu, "Procurar versão nova…", #selector(checkUpdate), key: "")
        }
        add(menu, "Atualizar sozinho", #selector(toggleAutoUpdate), key: "").state = atualizador.sozinho ? .on : .off
        let atual = NSMenuItem(title: "Versão \(atualizador.versao)", action: nil, keyEquivalent: "")
        atual.isEnabled = false
        menu.addItem(atual)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Sair do Retrovisor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    /// Menu principal (invisível num app de barra de menus, mas garante os atalhos ⌘N, ⌘W e ⌘Q).
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Retrovisor")
        appMenu.addItem(withTitle: "Como usar", action: #selector(showHelp), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Sair do Retrovisor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Arquivo")
        fileMenu.addItem(withTitle: "Nova miniatura", action: #selector(newMirror(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Identificar as telas", action: #selector(identifyScreens(_:)), keyEquivalent: "i")
        fileMenu.addItem(withTitle: "Fechar miniatura", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        NSApp.mainMenu = main
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Não foi possível alterar a abertura automática."
            alert.informativeText = "Verifique se o Retrovisor está na pasta Aplicativos.\n\(error.localizedDescription)"
            alert.runModal()
        }
    }

    @objc private func installUpdate() { atualizador.instalarAgora() }
    @objc private func toggleAutoUpdate() { atualizador.sozinho.toggle() }
    @objc private func checkUpdate() {
        Task {
            let resposta = await atualizador.procurar(manual: true)
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = resposta
            if atualizador.pronta != nil {
                alert.informativeText = "O Retrovisor fecha e abre de novo em poucos segundos. Se preferir, ele instala sozinho quando não estiver em uso."
                alert.addButton(withTitle: "Instalar agora")
                alert.addButton(withTitle: "Depois")
                if alert.runModal() == .alertFirstButtonReturn { atualizador.instalarAgora() }
            } else {
                alert.runModal()
            }
        }
    }

    @objc private func openPermission() {
        Self.openScreenRecordingSettings()
    }

    /// Fecha e abre o app de novo (necessário para o macOS aplicar a permissão de Gravação de Tela).
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    @objc private func relaunchApp() { Self.relaunch() }

    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showHelp() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Como usar o Retrovisor"
        alert.informativeText = """
        • Cada miniatura mostra, ao vivo, o que está em outra tela.
        • Passe o mouse sobre a miniatura: aparece um painel lateral com um botão por monitor (o nome aparece ao passar o mouse), o botão do modo controle e o botão de mais opções.
        • Botão direito na miniatura: escolher a tela, tamanho, fluidez, opacidade e mais.
        • Clique duplo: passa para a próxima tela.
        • Teclas 1 a 9 (com a miniatura selecionada): mostra a tela com esse número.
        • "Identificar as telas" mostra o número de cada monitor.
        • Arraste a miniatura para qualquer lugar; puxe as bordas para mudar o tamanho.
        • ⌘N abre outra miniatura; você pode ter várias ao mesmo tempo.

        Modo controle (botão da mãozinha no painel lateral, ou botão direito › "Controlar a tela por aqui"):
        • Clique, clique duplo, arraste e rolagem na miniatura acontecem na tela original; o cursor volta sozinho.
        • Depois do clique, o que você digitar vai para o app que foi clicado.
        • Para mover a miniatura: arraste pela faixa do alto ou segure ⌘ enquanto arrasta.
        • Para abrir o menu do Retrovisor: ⌃ clique (ou ⌥ + botão direito).
        • Na primeira vez, permita o Retrovisor em Ajustes › Privacidade e Segurança › Acessibilidade.
        """
        alert.runModal()
    }
}
