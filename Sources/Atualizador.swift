import Cocoa
import CryptoKit

/// Procura versões novas no GitHub, prepara em segundo plano e só troca quando o Retrovisor não está em uso:
/// com a tela bloqueada, sem miniaturas abertas, ao sair ou ao abrir.
@MainActor
final class Atualizador {
    struct Falha: Error { let texto: String }
    private struct Publicada: Decodable { struct Arquivo: Decodable { let name: String; let browser_download_url: URL; let digest: String? }; let tag_name: String; let assets: [Arquivo] }

    static let fonte: URL = {
        #if PROVA
        if let f = ProcessInfo.processInfo.environment["RETROVISOR_FONTE"] ?? UserDefaults.standard.string(forKey: "provaFonte") { return URL(string: f)! }
        #endif
        return URL(string: "https://api.github.com/repos/ginoterentimjr/retrovisor/releases/latest")!
    }()
    static let pasta = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Retrovisor", isDirectory: true)
    static let preparada = pasta.appendingPathComponent("nova/Retrovisor.app")
    static let assinatura = "Retrovisor (assinatura local)"

    let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private let numero = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    private(set) var pronta: String?
    private(set) var ocupado = false
    private var trocando = false
    private var relogio: Timer?
    /// Diz se há miniatura aberta: enquanto houver, nada é trocado sozinho.
    var emUso: () -> Bool = { true }

    var sozinho: Bool {
        get { UserDefaults.standard.object(forKey: "atualizarSozinho") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "atualizarSozinho"); if newValue { Task { await procurar() } } }
    }

    // MARK: Ao abrir

    /// Antes das miniaturas: aplica a versão já preparada ou coloca a assinatura fixa deste Mac. Devolve true quando o app vai reabrir.
    func aoAbrir() -> Bool {
        guard podeTrocar else { Self.anotar("Aberto fora de uma pasta gravável: sem atualização automática"); return false }
        let d = UserDefaults.standard
        if sozinho, let v = versaoPreparada(), d.string(forKey: "tentouTrocar") != v { d.set(v, forKey: "tentouTrocar"); trocar(Self.preparada, abrir: true); return true }
        guard !Self.assinadoAqui(Bundle.main.bundleURL), d.integer(forKey: "tentouAssinar") != numero else { return false }
        d.set(numero, forKey: "tentouAssinar")
        let copia = Self.pasta.appendingPathComponent("assinada/Retrovisor.app")
        do {
            try Self.limpar(copia.deletingLastPathComponent())
            try Self.executar("/usr/bin/ditto", [Bundle.main.bundlePath, copia.path])
            try Self.assinar(copia)
        } catch { Self.anotar("Sem a assinatura fixa: \(error)"); return false }
        // As permissões dadas às versões antigas não valem para a assinatura nova: limpa uma única vez, para o macOS pedir de novo.
        if !d.bool(forKey: "assinaturaFixa") {
            for s in ["ScreenCapture", "Accessibility"] { try? Self.executar("/usr/bin/tccutil", ["reset", s, Bundle.main.bundleIdentifier ?? ""]) }
            d.set(true, forKey: "assinaturaFixa")
        }
        trocar(copia, abrir: true)
        return true
    }

    func iniciar() {
        if !Self.assinadoAqui(Bundle.main.bundleURL) { Self.anotar("Versão \(versao) sem a assinatura fixa") } else { Self.anotar("Versão \(versao) aberta"); UserDefaults.standard.removeObject(forKey: "tentouAssinar") }
        pronta = versaoPreparada()
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.momentoLivre("tela bloqueada") } }
        relogio = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in Task { @MainActor in await self?.procurar() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.espera) { [weak self] in Task { await self?.procurar() } }
    }
    #if PROVA
    private static let espera = 3.0
    #else
    private static let espera = 45.0
    #endif

    // MARK: Procurar e preparar

    @discardableResult
    func procurar(manual: Bool = false) async -> String {
        guard !ocupado, !trocando else { return "A procura já está em andamento." }
        guard manual || sozinho else { return "" }
        guard podeTrocar else { return "Coloque o Retrovisor na pasta Aplicativos para que ele se atualize." }
        ocupado = true; defer { ocupado = false }
        do {
            let (d, r) = try await URLSession.shared.data(for: URLRequest(url: Self.fonte, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20))
            if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw Falha(texto: "O GitHub respondeu \(h.statusCode).") }
            let p = try JSONDecoder().decode(Publicada.self, from: d)
            let nova = p.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            guard let n = Int(nova.split(separator: ".").last ?? ""), n > numero else { return "Você já tem a versão mais nova (\(versao))." }
            if versaoPreparada() == nova { pronta = nova; return "A versão \(nova) está pronta." }
            guard let a = p.assets.first(where: { $0.name == "Retrovisor.zip" }), let soma = a.digest?.replacingOccurrences(of: "sha256:", with: "") else { throw Falha(texto: "A versão \(nova) foi publicada sem o código de conferência.") }
            let (arq, _) = try await URLSession.shared.download(from: a.browser_download_url)
            try await Task.detached { try Self.preparar(arq, versao: nova, soma: soma) }.value
            pronta = nova; Self.anotar("Versão \(nova) pronta; será instalada quando o Retrovisor não estiver em uso")
            if sozinho, !emUso() { momentoLivre("sem miniaturas abertas") }
            return "A versão \(nova) está pronta."
        } catch {
            let t = (error as? Falha)?.texto ?? error.localizedDescription; Self.anotar("A atualização não avançou: \(t)")
            return "Não foi possível buscar a versão nova. \(t)"
        }
    }

    private nonisolated static func preparar(_ zip: URL, versao: String, soma: String) throws {
        let s = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard s == soma.lowercased() else { throw Falha(texto: "O arquivo baixado não confere com o publicado. Nada foi alterado.") }
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Retrovisor", isDirectory: true)
        let vem = base.appendingPathComponent("chegando", isDirectory: true); try limpar(vem)
        try executar("/usr/bin/ditto", ["-x", "-k", zip.path, vem.path])
        let app = vem.appendingPathComponent("Retrovisor.app")
        guard let i = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), i["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, i["CFBundleShortVersionString"] as? String == versao else { throw Falha(texto: "O pacote baixado não é o da versão \(versao).") }
        try executar("/usr/bin/codesign", ["--verify", "--strict", app.path])
        try assinar(app)
        let destino = base.appendingPathComponent("nova", isDirectory: true); try? FileManager.default.removeItem(at: destino); try FileManager.default.moveItem(at: vem, to: destino)
    }

    // MARK: Trocar

    func momentoLivre(_ motivo: String) {
        guard sozinho, !trocando, versaoPreparada() != nil else { return }
        Self.anotar("Momento livre: \(motivo)"); trocar(Self.preparada, abrir: true); NSApp.terminate(nil)
    }
    func instalarAgora() { guard !trocando, versaoPreparada() != nil else { return }; trocar(Self.preparada, abrir: true); NSApp.terminate(nil) }
    func aoSair() { if sozinho, !trocando, podeTrocar, versaoPreparada() != nil { trocar(Self.preparada, abrir: false) } }

    private func trocar(_ novo: URL, abrir: Bool) {
        guard let roteiro = Bundle.main.url(forResource: "trocar", withExtension: "sh") else { return }
        // O roteiro roda de uma cópia, porque o aplicativo que o contém será substituído.
        let copia = Self.pasta.appendingPathComponent("trocar.sh"); try? FileManager.default.removeItem(at: copia); try? FileManager.default.copyItem(at: roteiro, to: copia)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = [copia.path, String(ProcessInfo.processInfo.processIdentifier), novo.path, Bundle.main.bundlePath, abrir ? "abrir" : "fechado"]
        do { try p.run(); trocando = true } catch { Self.anotar("A troca não começou: \(error.localizedDescription)") }
    }

    // MARK: Apoio

    private var podeTrocar: Bool {
        let a = Bundle.main.bundleURL, f = FileManager.default
        return a.pathExtension == "app" && !a.path.contains("/AppTranslocation/") && f.isWritableFile(atPath: a.deletingLastPathComponent().path) && f.isWritableFile(atPath: a.path)
    }
    private func versaoPreparada() -> String? {
        guard let i = NSDictionary(contentsOf: Self.preparada.appendingPathComponent("Contents/Info.plist")), i["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, let n = Int(i["CFBundleVersion"] as? String ?? ""), n > numero, Self.assinadoAqui(Self.preparada) else { return nil }
        return i["CFBundleShortVersionString"] as? String
    }
    nonisolated static func assinadoAqui(_ app: URL) -> Bool {
        var c: SecStaticCode?, i: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &c) == errSecSuccess, let c, SecStaticCodeCheckValidity(c, [], nil) == errSecSuccess,
              SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &i) == errSecSuccess, let l = (i as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate], let f = l.first else { return false }
        return SecCertificateCopySubjectSummary(f) as String? == "Retrovisor (assinatura local)"
    }
    private nonisolated static func assinar(_ app: URL) throws {
        guard let r = Bundle.main.url(forResource: "assinar", withExtension: "sh") else { throw Falha(texto: "Falta o roteiro de assinatura.") }
        do { try executar("/bin/bash", [r.path, app.path]) } catch { throw Falha(texto: "O macOS não aceitou a assinatura deste Mac.") }
    }
    private nonisolated static func limpar(_ p: URL) throws { try? FileManager.default.removeItem(at: p); try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true) }
    private nonisolated static func executar(_ c: String, _ a: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: c); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw Falha(texto: "\((c as NSString).lastPathComponent) não concluiu (\(p.terminationStatus)).") }
    }
    /// Registro curto em ~/Library/Logs/Retrovisor.log.
    nonisolated static func anotar(_ t: String) {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Retrovisor.log"), d = Data("\(f.string(from: Date()))  \(t)\n".utf8)
        if let h = try? FileHandle(forWritingTo: u) { if (try? h.seekToEnd()) ?? 0 > 300_000 { try? h.truncate(atOffset: 0) }; try? h.write(contentsOf: d); try? h.close() } else { try? d.write(to: u) }
    }
}
