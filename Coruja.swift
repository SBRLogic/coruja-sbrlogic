// Coruja SBRLogic 🦉: decide se o Mac dorme ou fica acordado quando você fecha a tampa.
// App de barra de menu num arquivo só. Build: ./build.sh (só precisa das Command Line Tools).
//
// Por baixo: sem monitor externo, o único jeito de o macOS não dormir de tampa fechada é
// `pmset disablesleep 1`, que exige root (`caffeinate` não segura tampa fechada).
// Na primeira vez o app pede senha de admin e libera só esse comando (ver `Permissao`).

import AppKit
import Combine
import CryptoKit
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI
import UserNotifications

// MARK: - Entrada

@main
enum Entrada {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.count > 2, args[1] == "--desenhos" { Desenho.exportar(para: args[2]); return }
        if args.count > 2, args[1] == "--previa" { Previa.salvar(em: args[2]); return }
        if args.contains("--teste") { exit(Teste.rodar()) }
        if args.contains("--chave-nova") { Chave.nova(); return } // só pra quem publica (ver build.sh)
        if args.contains("--chave-publica") { exit(Chave.publica()) }
        if args.count > 2, args[1] == "--assinar" { exit(Chave.assinar(args[2])) }
        if args.count > 2, args[1] == "--ler-licenca" { // confere uma licença com a chave pública embutida
            guard let l = Licenca.ler(args[2]) else { print("invalida"); exit(1) }
            print("valida=\(l.valida) email=\(l.email) ate=\(Fmt.data(l.ate))")
            exit(l.valida ? 0 : 1)
        }
        if args.count > 3, args[1] == "--emitir-licenca" { // chave privada das licenças pelo stdin
            exit(Licenca.emitirPelaLinhaDeComando(email: args[2], dias: Int(args[3]) ?? 30))
        }
        if args.count > 3, args[1] == "--conferir" {
            exit(Atualizacao.assinaturaValida(FileManager.default.contents(atPath: args[2]) ?? Data(), args[3]) ? 0 : 1)
        }
        let app = NSApplication.shared
        let delegado = Delegado()
        app.delegate = delegado
        app.setActivationPolicy(.accessory) // só barra de menu, sem ícone no Dock
        withExtendedLifetime(delegado) { app.run() }
    }
}

/// Timer, notificação, sinal e IOKit já chamam a gente na fila principal: entra na MainActor direto.
/// (`MainActor.assumeIsolated` checaria isso em runtime, mas no Intel com macOS 12 essa checagem depende
/// de uma biblioteca de compatibilidade que as Command Line Tools não trazem. O app não usa async/await.)
func principal(_ bloco: @MainActor () -> Void) {
    withoutActuallyEscaping(bloco) { unsafeBitCast($0, to: (() -> Void).self)() }
}

/// A coruja na barra de menu e o painel num popover. AppKit puro pra rodar desde o macOS 12
/// (o MenuBarExtra do SwiftUI só existe do 13 em diante).
@MainActor
final class Delegado: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var observador: AnyCancellable?
    private var observadorMural: AnyCancellable?
    private var sinal: DispatchSourceSignal?
    private var letreiroIndice = 0
    private var animacao: Timer?
    private var quadro = 0
    private var eventoVisto: String? // compromisso cujo aviso a pessoa já viu (clicou na coruja)
    private var eventoNotificado: String? // compromisso que já ganhou notificação (uma vez só)
    private var testeAte = Date.distantPast // "Ver como a coruja avisa": anima por uns segundos sem compromisso

    func applicationDidFinishLaunching(_ notification: Notification) {
        let painel = NSHostingController(rootView: Painel(c: Coruja.shared))
        if #available(macOS 13.0, *) { painel.sizingOptions = .preferredContentSize }
        popover.contentViewController = painel
        popover.behavior = .transient
        popover.delegate = self
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(alternar)
        self.item = item
        mostrarNaBarra(Coruja.shared.naBarra) // sempre aplica: o macOS lembra sozinho que o item estava escondido
        atualizar()
        observador = Coruja.shared.objectWillChange.sink { [weak self] _ in
            // o objectWillChange chega antes da mudança: atualiza na próxima volta
            DispatchQueue.main.async { principal { self?.atualizar() } }
        }

        Coruja.shared.ligarLoginNaPrimeiraVez()
        NSApp.mainMenu = Self.menuPrincipal()

        // A cada 5 s o letreiro troca e a coruja confere se tem compromisso chegando. Os dados se renovam a cada 10 min,
        // mesmo de janela fechada: com o letreiro ligado, tudo; sem ele, só e-mails e agenda (pro aviso de compromisso).
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            principal {
                self?.girarLetreiro()
                self?.conferirAlerta()
            }
        }
        Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in principal { Delegado.renovar() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { principal { Delegado.renovar() } }
        // Só a agenda, a cada 2 min: compromisso criado em cima da hora ainda ganha o aviso.
        Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { _ in principal { Contas.shared.atualizarAgenda() } }
        NotificationCenter.default.addObserver(forName: .corujaTestarAviso, object: nil, queue: .main) { [weak self] _ in
            principal { self?.testarAviso() }
        }
        observadorMural = Mural.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { principal { self?.girarLetreiro(avancar: false) } }
        }

        // Procura versão nova 10 s depois de abrir e depois uma vez por dia.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { principal { Coruja.shared.procurarAtualizacao(manual: false) } }
        Timer.scheduledTimer(withTimeInterval: 86_400, repeats: true) { _ in
            principal { Coruja.shared.procurarAtualizacao(manual: false) }
        }

        // `pkill Coruja` também passa pelo encerramento normal, que devolve o sono.
        signal(SIGTERM, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        s.setEventHandler { principal { NSApp.terminate(nil) } }
        s.resume()
        sinal = s
    }

    func applicationWillTerminate(_ notification: Notification) {
        Coruja.shared.aoSair()
    }

    /// Clicou no ícone do Dock ou abriu o app de novo pelo Finder ou Spotlight: mostra a janela grande.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Coruja.shared.abrirJanela()
        return false
    }

    /// Sem a coruja na barra, vira app comum: ícone no Dock, ⌘Tab e janela grande (a Janela não tira do Dock ao fechar).
    private func mostrarNaBarra(_ sim: Bool) {
        guard !sim else { item?.isVisible = true; return }
        popover.performClose(nil) // fecha antes de sumir com o item em que o popover se apoia
        item?.isVisible = false
        Coruja.shared.abrirJanela()
    }

    /// Menu do app, que só aparece com a janela grande aberta: ⌘W fecha, ⌃⌘F põe em tela cheia e copiar/colar funcionam.
    /// ⌘Q fecha só a janela (a coruja continua ligada); sair de vez é o item "Sair da Coruja".
    private static func menuPrincipal() -> NSMenu {
        let principal = NSMenu()
        func item(_ titulo: String, _ acao: Selector, _ tecla: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: titulo, action: acao, keyEquivalent: tecla)
            i.keyEquivalentModifierMask = mods
            return i
        }
        func submenu(_ titulo: String, _ itens: [NSMenuItem]) {
            let pai = NSMenuItem(title: titulo, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: titulo)
            itens.forEach(menu.addItem)
            pai.submenu = menu
            principal.addItem(pai)
        }
        submenu("Coruja SBRLogic", [
            item("Sobre a Coruja SBRLogic", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Fechar a janela (a coruja continua ligada)", #selector(NSWindow.performClose(_:)), "q"),
            item("Sair da Coruja", #selector(NSApplication.terminate(_:)), ""),
        ])
        submenu("Editar", [
            item("Desfazer", Selector(("undo:")), "z"),
            .separator(),
            item("Recortar", #selector(NSText.cut(_:)), "x"),
            item("Copiar", #selector(NSText.copy(_:)), "c"),
            item("Colar", #selector(NSText.paste(_:)), "v"),
            item("Selecionar tudo", #selector(NSText.selectAll(_:)), "a"),
        ])
        submenu("Janela", [
            item("Fechar", #selector(NSWindow.performClose(_:)), "w"),
            item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Tela cheia", #selector(NSWindow.toggleFullScreen(_:)), "f", [.control, .command]),
        ])
        return principal
    }

    private func atualizar() {
        if animacao == nil { item?.button?.image = Desenho.barra(acordada: Coruja.shared.acordada) }
        if item?.isVisible != Coruja.shared.naBarra { mostrarNaBarra(Coruja.shared.naBarra) }
        if popover.isShown { ajustarTamanho() }
    }

    private static func renovar() {
        if Mural.shared.letreiro { Mural.shared.atualizar() } else { Contas.shared.atualizar() }
    }

    /// Compromisso começando em até 10 minutos: a coruja fica de cabeça pra baixo, balançando e piscando,
    /// até a hora dele ou até alguém clicar nela.
    private func conferirAlerta() {
        let evento = Contas.shared.eventoImediato
        if let evento, evento.id != eventoNotificado { // uma notificação por compromisso: aparece mesmo com a coruja escondida na barra
            eventoNotificado = evento.id
            let minutos = max(1, Int(ceil(evento.inicio.timeIntervalSinceNow / 60)))
            Aviso.mandar(evento.inicio <= Date() ? "Começou agora: \(evento.titulo)" : "Em \(minutos) min: \(evento.titulo)",
                         "Às \(Fmt.hora(evento.inicio))" + (evento.lugar.map { " · \($0)" } ?? ""))
        }
        let alertar = (evento != nil && evento?.id != eventoVisto) || Date() < testeAte
        if alertar, animacao == nil {
            quadro = 0
            animacao = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in principal { self?.animarCoruja() } }
        } else if !alertar, let animacao {
            animacao.invalidate()
            self.animacao = nil
            atualizar()
        }
    }

    /// Mostra o aviso de compromisso por 12 segundos, com uma notificação de exemplo, pra ver como é.
    private func testarAviso() {
        testeAte = Date().addingTimeInterval(12)
        Aviso.mandar("Em 10 min: Reunião de exemplo", "É assim que a coruja avisa dos seus compromissos.")
        conferirAlerta()
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.2) { [weak self] in principal { self?.conferirAlerta() } }
    }

    private func animarCoruja() {
        quadro += 1
        let piscando = quadro % 14 < 2 // fecha os olhos por 0,2 s a cada 1,4 s
        let balanco = sin(Double(quadro) * 0.3) * 14 // balança uns 14° pra cada lado, pendurada de cabeça pra baixo
        item?.button?.image = Desenho.barra(acordada: !piscando).girada(180 + CGFloat(balanco))
    }

    /// Passa o próximo texto do letreiro (ou só redesenha o atual quando um dado muda).
    /// Largura fixa pra não empurrar os outros ícones; sem nada pra mostrar, volta a ser só a coruja.
    private func girarLetreiro(avancar: Bool = true) {
        guard let item, let botao = item.button else { return }
        let textos = Mural.shared.textosLetreiro()
        guard !textos.isEmpty else {
            if item.length != NSStatusItem.variableLength {
                botao.title = ""
                botao.imagePosition = .imageOnly
                item.length = NSStatusItem.variableLength
            }
            return
        }
        if avancar { letreiroIndice += 1 }
        let texto = " " + textos[letreiroIndice % textos.count]
        item.length = 182
        botao.imagePosition = .imageLeft
        botao.alignment = .left
        guard botao.title != texto else { return }
        if avancar {
            botao.wantsLayer = true
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.35
            botao.layer?.add(fade, forKey: "letreiro")
        }
        botao.attributedTitle = NSAttributedString(string: texto, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
        ])
    }

    /// Do macOS 13 em diante o NSHostingController já avisa o popover do tamanho; no 12 a gente mede.
    private func ajustarTamanho() {
        if #unavailable(macOS 13.0), let v = popover.contentViewController?.view { popover.contentSize = v.fittingSize }
    }

    @objc private func alternar() {
        guard let botao = item?.button else { return }
        if animacao != nil { // viu o aviso: a coruja volta ao normal até o próximo compromisso
            eventoVisto = Contas.shared.eventoImediato?.id
            conferirAlerta()
        }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        ajustarTamanho()
        NSApp.activate(ignoringOtherApps: true) // sem isso o popover não fecha ao clicar fora
        popover.show(relativeTo: botao.bounds, of: botao, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        Coruja.shared.painelAberto = true
    }
}

extension Delegado: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) { Coruja.shared.painelAberto = false }
}

// MARK: - Modos

enum Modo: String, CaseIterable, Identifiable {
    case dormir, acordado, tomada, tempo, processo
    var id: String { rawValue }

    var icone: String {
        switch self {
        case .dormir: "moon.zzz.fill"
        case .acordado: "eye.fill"
        case .tomada: "powerplug.fill"
        case .tempo: "timer"
        case .processo: "terminal.fill"
        }
    }

    var titulo: String {
        switch self {
        case .dormir: "Dormir ao fechar"
        case .acordado: "Ficar acordado"
        case .tomada: "Só na tomada"
        case .tempo: "Por um tempo"
        case .processo: "Até um processo terminar"
        }
    }

    var detalhe: String {
        switch self {
        case .dormir: "Padrão do macOS"
        case .acordado: "Tampa fechada e tudo rodando"
        case .tomada: "No carregador fica, na bateria dorme"
        case .tempo: "Acabou o tempo, o Mac dorme sozinho"
        case .processo: "Terminou o processo, o Mac dorme"
        }
    }
}

/// Modo Pouca Energia do macOS. "Abaixo de 20%" é da coruja: liga quando a bateria cai de 20% e desliga na tomada.
enum PoucaEnergia: String, CaseIterable, Identifiable {
    case nunca, naBateria, abaixo20, sempre
    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .nunca: "Nunca"
        case .naBateria: "Na bateria"
        case .abaixo20: "Abaixo de 20%"
        case .sempre: "Sempre"
        }
    }

    /// Os `pmset` de cada escolha (todos liberados na regra do sudoers).
    var comandos: [[String]] {
        switch self {
        case .nunca, .abaixo20: [["-a", "lowpowermode", "0"]]
        case .sempre: [["-a", "lowpowermode", "1"]]
        case .naBateria: [["-b", "lowpowermode", "1"], ["-c", "lowpowermode", "0"]]
        }
    }

    /// O que está configurado no sistema, lido do `pmset -g custom`.
    static func doSistema(_ texto: String) -> PoucaEnergia {
        var secao = "", bateria = 0, tomada = 0
        for linha in texto.split(separator: "\n") {
            if linha.hasPrefix("Battery Power") { secao = "b" } else if linha.hasPrefix("AC Power") { secao = "c" }
            let p = linha.split(separator: " ", omittingEmptySubsequences: true)
            guard p.count == 2, p[0] == "lowpowermode", let v = Int(p[1]) else { continue }
            if secao == "b" { bateria = v } else if secao == "c" { tomada = v }
        }
        return switch (bateria, tomada) {
        case (1, 1): .sempre
        case (1, _): .naBateria
        default: .nunca
        }
    }
}

// MARK: - O cérebro

@MainActor
final class Coruja: ObservableObject {
    static let shared = Coruja()

    @Published private(set) var leitura = Leitura()
    @Published private(set) var uso = Uso()
    @Published private(set) var modo: Modo = .dormir
    @Published private(set) var prazo: Date?
    @Published private(set) var alvo: Proc?
    @Published private(set) var trava: String?
    @Published private(set) var pendente = false
    @Published private(set) var autorizado = false
    @Published private(set) var autorizando = false
    @Published private(set) var diario: [Sessao] = []
    @Published var erro: String?
    @Published private(set) var info: String?
    private var procurando = false

    @Published var travarAoFechar = true { didSet { ud.set(travarAoFechar, forKey: "travar") } }
    @Published var piar = true { didSet { ud.set(piar, forKey: "piar") } }
    /// Desligado, a coruja sai da barra de cima e vira app de Dock: tudo pela janela grande.
    @Published var naBarra = true { didSet { ud.set(naBarra, forKey: "naBarra") } }
    @Published var guardaCalor = true { didSet { ud.set(guardaCalor, forKey: "calor"); tick() } }
    @Published var bateriaMin = 15 { didSet { ud.set(bateriaMin, forKey: "bateriaMin"); tick() } }
    @Published var cafezinho = false { didSet { ud.set(cafezinho, forKey: "cafe"); cafe() } }
    @Published var avisosBateria = true { didSet { ud.set(avisosBateria, forKey: "avisosBateria") } }
    @Published private(set) var cuidados: [Cuidado] = []
    @Published private(set) var poucaEnergia: PoucaEnergia = .nunca
    @Published var gastoesAbertos = false { didSet { if gastoesAbertos { medirGastos() } } }
    @Published private(set) var gastoes: [Gastao] = []
    @Published private(set) var discos: [URL] = [] // discos externos e imagens montadas que dá pra ejetar
    var painelAberto = false { didSet { if painelAberto, gastoesAbertos { medirGastos() } } }

    // Estado só da tela. Fica aqui porque no SDK novo @State virou macro, e a macro só vem com o Xcode.
    @Published var processos: [Proc] = []
    @Published var escolhendo = false
    @Published var ajustesAbertos = false

    // Pro
    @Published private(set) var licenca: Licenca?
    @Published var planosAbertos = false
    @Published var chaveDigitada = ""
    @Published private(set) var erroLicenca: String?
    @Published var historico: [Historico.Ponto] = []
    @Published private(set) var windows: [String: Bool] = [:]
    @Published private(set) var avisoWindows: String?
    var pro: Bool { licenca?.valida ?? false }
    // Pix do Pro (a conversa com o servidor fica em Janela.swift)
    @Published var emailPix = ""
    @Published var pix: CobrancaPix?
    @Published var pixStatus: String?
    var pixVigia: Timer?
    private var lembreteRenovacaoEm = Date.distantPast

    private let ud = UserDefaults.standard
    private var relogio: Timer?
    private var ultimaTentativa: (valor: Bool, quando: Date)?
    private var ultimaTampa = false
    private var segurarAte: Date?
    private var sessao: Sessao?
    private var cafeID: IOPMAssertionID = 0
    private var cheiaDesde: Date? // desde quando está em 100% na tomada
    private var avisadoEm: [String: Date] = [:]
    private var lpmAuto = false // a coruja ligou o Modo Pouca Energia sozinha (abaixo de 20%)
    private var lpmTentouEm = Date.distantPast
    private var reaplicarPoucaEnergia = false
    private var medindoGastos = false
    private var ultimaAnotacao = Date.distantPast
    private var atividade: NSObjectProtocol?

    init() {
        ud.register(defaults: ["travar": true, "piar": true, "calor": true, "bateriaMin": 15, "avisosBateria": true, "naBarra": true])
        leitura = Sensor.ler()
        ultimaTampa = leitura.tampaFechada
        autorizado = Permissao.instalada
        if let salvo = ud.string(forKey: "modo"), let m = Modo(rawValue: salvo) {
            modo = m
        } else { // 1ª vez: respeita o que o Mac já faz hoje, e guarda pra sobreviver a um reinício
            modo = leitura.sonoDesligado ? .acordado : .dormir
            ud.set(modo.rawValue, forKey: "modo")
        }
        travarAoFechar = ud.bool(forKey: "travar")
        piar = ud.bool(forKey: "piar")
        naBarra = ud.bool(forKey: "naBarra")
        guardaCalor = ud.bool(forKey: "calor")
        bateriaMin = ud.integer(forKey: "bateriaMin")
        cafezinho = ud.bool(forKey: "cafe") // o didSet já liga o cafezinho se estava ligado
        avisosBateria = ud.bool(forKey: "avisosBateria")
        // Vale o que está no sistema (pode ter mudado nos Ajustes); "abaixo de 20%" só a coruja conhece.
        if let token = ud.string(forKey: "licenca") { licenca = Licenca.ler(token) }
        let lpmDoSistema = PoucaEnergia.doSistema(Shell.rodar("/usr/bin/pmset", ["-g", "custom"]).saida)
        poucaEnergia = ud.string(forKey: "poucaEnergia") == PoucaEnergia.abaixo20.rawValue && lpmDoSistema == .nunca
            ? .abaixo20 : lpmDoSistema
        if let dados = ud.data(forKey: "diario"), let d = try? JSONDecoder().decode([Sessao].self, from: dados) {
            diario = d
        }

        // Sem App Nap: as proteções precisam rodar na hora certa mesmo de tampa fechada.
        atividade = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Coruja de olho na tampa e na bateria")
        relogio = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            principal { Coruja.shared.tick() }
        }
        Tampa.observar { fechada in Coruja.shared.tampaMudou(fechada: fechada) }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            principal { Coruja.shared.vaiDormir() }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            principal { Coruja.shared.acordou() }
        }
        tick()
    }

    // MARK: O que a tela mostra

    /// Monitor externo + tomada: o próprio macOS já não dorme de tampa fechada (modo clamshell).
    var nativo: Bool { leitura.monitorExterno && leitura.naTomada }
    /// Se fechar a tampa agora, o Mac continua ligado?
    var acordada: Bool { leitura.sonoDesligado || nativo }

    var titulo: String {
        if leitura.sonoDesligado { return "Pode fechar a tampa" }
        if nativo { return "Modo monitor" }
        return "Fechou, dormiu"
    }

    var frase: String {
        if let trava { return trava }
        if leitura.sonoDesligado {
            switch modo {
            case .acordado: return "O Mac segue ligado de tampa fechada até você mudar aqui."
            case .tomada: return "Tá na tomada, então eu seguro o Mac ligado."
            case .tempo:
                let fim = prazo ?? Date()
                return "Fico acordada até \(Fmt.hora(fim)), faltam \(Fmt.duracao(fim.timeIntervalSinceNow))."
            case .processo: return "Fico acordada até “\(alvo?.nome ?? "o processo")” terminar. Aí o Mac dorme."
            case .dormir:
                return autorizado
                    ? "Devolvendo o sono normal…"
                    : "O sono está desligado no sistema (alguém rodou pmset). Autorize que eu devolvo."
            }
        }
        if nativo { return "Monitor externo + tomada: o próprio macOS já segura o Mac ligado de tampa fechada." }
        if pendente { return "Falta autorizar pra eu segurar o Mac acordado." }
        if modo == .tomada { return "Na bateria eu deixo dormir. Pluga na tomada que eu seguro." }
        return "Fechar a tampa põe o Mac pra dormir, como sempre."
    }

    func detalhe(_ m: Modo) -> String {
        guard m == modo else { return m.detalhe }
        switch m {
        case .dormir: return m.detalhe
        case .acordado: return "Durmo se a bateria chegar a \(bateriaMin)%"
        case .tomada: return leitura.naTomada ? "Na tomada agora: seguro acordado" : "Na bateria agora: deixo dormir"
        case .tempo: return prazo.map { "Até \(Fmt.hora($0)) · faltam \(Fmt.duracao($0.timeIntervalSinceNow))" } ?? m.detalhe
        case .processo: return alvo.map { "Até “\($0.nome)” terminar" } ?? m.detalhe
        }
    }

    // MARK: Ações

    func tocou(_ m: Modo) {
        if m == .tempo {
            if modo != .tempo { porTempo(3600) }
            return
        }
        definir(m)
        aplicarAgora()
    }

    func porTempo(_ segundos: TimeInterval) {
        definir(.tempo)
        prazo = Date() + segundos
        aplicarAgora()
    }

    func vigiar(_ p: Proc) {
        definir(.processo)
        alvo = p
        aplicarAgora()
    }

    func dormirJa() {
        if leitura.sonoDesligado {
            guard autorizado else {
                erro = "O sono está desligado no sistema. Autorize e eu consigo pôr o Mac pra dormir."
                return
            }
            sudoPmset(false)
        }
        dormirAgora()
    }

    func apagarTela() { Shell.rodar("/usr/bin/pmset", ["displaysleepnow"]) }

    func travarJa() { Tela.travar() }

    func abrirJanela() { Janela.shared.abrir() }

    /// Os ícones dos outros apps quem esconde é o próprio macOS: do 26 em diante, Barra de Menus > Permitir na Barra
    /// de Menus (uma chave por app, e lá também dá pra esconder a barra inteira); no 13 ao 15, Central de Controle.
    func abrirAjustesDaBarra() {
        let painel: String
        if #available(macOS 13.0, *) { painel = "com.apple.ControlCenter-Settings.extension" } else { painel = "com.apple.preference.dock" }
        if let url = URL(string: "x-apple.systempreferences:\(painel)") { NSWorkspace.shared.open(url) }
    }

    // MARK: Pro

    func ativarLicenca() {
        let token = chaveDigitada.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let l = Licenca.ler(token) else {
            erroLicenca = "Essa chave não confere. Veja se copiou ela inteira."
            return
        }
        guard l.valida else {
            erroLicenca = "Essa chave venceu em \(Fmt.data(l.ate))."
            return
        }
        instalarLicenca(token)
        erroLicenca = nil
        chaveDigitada = ""
    }

    /// Guarda e passa a usar a licença, se ela conferir e estiver no prazo (vem da chave colada ou do Pix pago).
    @discardableResult
    func instalarLicenca(_ token: String) -> Bool {
        guard let l = Licenca.ler(token), l.valida else { return false }
        ud.set(token, forKey: "licenca")
        licenca = l
        return true
    }

    /// Faltando 3 dias ou menos pro Pro vencer, avisa uma vez por dia.
    private func lembrarRenovacao() {
        guard let l = licenca, l.valida, Date().timeIntervalSince(lembreteRenovacaoEm) > 86_400 else { return }
        let dias = Int(ceil(l.ate.timeIntervalSinceNow / 86_400))
        guard dias <= 3 else { return }
        lembreteRenovacaoEm = Date()
        Aviso.mandar("Seu Pro vence em \(dias) dia\(dias == 1 ? "" : "s")", "Renove com Pix: clique na coruja > ⤢ > Meu plano.")
    }

    func lerAjustesWindows() {
        var w: [String: Bool] = [:]
        for a in VimDoWindows.lista { w[a.id] = VimDoWindows.ler(a.id) }
        windows = w
    }

    func mudarAjusteWindows(_ a: AjusteWindows, _ ligar: Bool) {
        guard pro else {
            planosAbertos = true
            return
        }
        VimDoWindows.gravar(a.id, ligar)
        windows[a.id] = VimDoWindows.ler(a.id)
        avisoWindows = a.precisaSair
            ? "Pronto. \"\(a.titulo)\" passa a valer depois que você sair e entrar de novo na sua conta (menu da Apple > Encerrar Sessão)."
            : nil
    }

    // MARK: Modo Pouca Energia

    func escolherPoucaEnergia(_ p: PoucaEnergia) {
        poucaEnergia = p
        ud.set(p.rawValue, forKey: "poucaEnergia")
        lpmAuto = false
        aplicarPoucaEnergia()
    }

    private func aplicarPoucaEnergia(podeRenovar: Bool = true) {
        guard autorizado else {
            reaplicarPoucaEnergia = true
            autorizar()
            return
        }
        for args in poucaEnergia.comandos where !pmsetAdmin(args).ok {
            if podeRenovar { // autorização de antes da 1.5 só tinha os comandos de sono: renova uma vez
                reaplicarPoucaEnergia = true
                info = "Pra mexer no Modo Pouca Energia preciso renovar a autorização (senha de admin, uma vez)."
                autorizar()
            } else {
                info = "Não consegui mexer no Modo Pouca Energia."
            }
            return
        }
        info = nil
        leitura.poucaEnergia = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// "Abaixo de 20%": liga na bateria quando cai de 20% e desliga quando volta pra tomada.
    /// Só desfaz o que a própria coruja ligou: se você mexeu pela Central de Controle, fica como você deixou.
    private func cuidarDaPoucaEnergia() {
        guard poucaEnergia == .abaixo20, autorizado, Date().timeIntervalSince(lpmTentouEm) > 60 else { return }
        let quer = !leitura.naTomada && (leitura.bateria ?? 100) <= 20
        if quer, !leitura.poucaEnergia, !lpmAuto {
            lpmTentouEm = Date()
            guard pmsetAdmin(["-a", "lowpowermode", "1"]).ok else { return }
            lpmAuto = true
            Aviso.mandar("Modo Pouca Energia ligado",
                         "A bateria chegou a \(leitura.bateria ?? 20)%: liguei o Modo Pouca Energia pra ela durar mais.")
        } else if !quer, lpmAuto {
            lpmTentouEm = Date()
            if pmsetAdmin(["-a", "lowpowermode", "0"]).ok { lpmAuto = false }
        }
    }

    @discardableResult
    private func pmsetAdmin(_ args: [String]) -> (ok: Bool, saida: String) {
        Shell.rodar("/usr/bin/sudo", ["-n", "/usr/bin/pmset"] + args)
    }

    // MARK: Quem gasta bateria e discos

    /// Só mede com o painel aberto e a lista expandida: o `top` leva uns segundos e não vale rodar à toa.
    private func medirGastos() {
        guard !medindoGastos else { return }
        medindoGastos = true
        DispatchQueue.global().async {
            let g = Gastos.ler()
            DispatchQueue.main.async {
                principal {
                    Coruja.shared.gastoes = g
                    Coruja.shared.medindoGastos = false
                }
            }
        }
    }

    private func lerDiscos() {
        let chaves: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey]
        let montados = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: chaves, options: [.skipHiddenVolumes]) ?? []
        let ejetaveis = montados.filter { u in
            guard u.path != "/", let v = try? u.resourceValues(forKeys: Set(chaves)), v.volumeIsLocal == true else { return false }
            return v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false
        }
        if ejetaveis != discos { discos = ejetaveis }
    }

    func ejetarTudo() {
        let alvos = discos
        info = "Ejetando…"
        DispatchQueue.global().async {
            // dois volumes do mesmo HD saem juntos: conta como falha só o que continuou montado
            let falhas = alvos.filter { d in
                Shell.rodar("/usr/sbin/diskutil", ["eject", d.path])
                return FileManager.default.fileExists(atPath: d.path)
            }.map(\.lastPathComponent)
            DispatchQueue.main.async {
                principal {
                    let c = Coruja.shared
                    c.info = falhas.isEmpty
                        ? "Pronto, pode tirar o cabo."
                        : "Não consegui ejetar \(falhas.joined(separator: ", ")): algum app ainda está usando."
                    c.lerDiscos()
                }
            }
        }
    }

    func autorizar() {
        guard !autorizando else { return }
        autorizando = true
        DispatchQueue.global().async { // a janela de senha trava quem chama: espera fora da fila principal
            let ok = Permissao.instalar()
            DispatchQueue.main.async {
                principal {
                    let c = Coruja.shared
                    c.autorizando = false
                    c.autorizado = Permissao.instalada
                    if !ok, !c.autorizado { c.erro = "Sem autorização eu só consigo olhar, não mexer." }
                    c.ultimaTentativa = nil
                    c.tick()
                    if c.reaplicarPoucaEnergia { // tinha pedido pra mexer no Modo Pouca Energia antes de autorizar
                        c.reaplicarPoucaEnergia = false
                        if ok { c.aplicarPoucaEnergia(podeRenovar: false) }
                    }
                }
            }
        }
    }

    func desautorizar() {
        DispatchQueue.global().async {
            let ok = Permissao.remover()
            DispatchQueue.main.async {
                principal {
                    let c = Coruja.shared
                    c.autorizado = Permissao.instalada
                    if ok { c.definir(.dormir) }
                    c.tick()
                }
            }
        }
    }

    /// Abrir junto com o Mac. Vem ligado: as proteções de bateria e calor só funcionam com a coruja aberta.
    var abreNoLogin: Bool {
        get { Login.ligado }
        set {
            ud.set(true, forKey: "loginDecidido")
            do { try Login.definir(newValue) } catch { erro = "Não consegui mexer no abrir junto com o Mac: \(error.localizedDescription)" }
            objectWillChange.send()
        }
    }

    /// Na primeira vez que abre, já se coloca pra abrir junto com o Mac (o macOS avisa). Desligou em Ajustes, fica desligado.
    func ligarLoginNaPrimeiraVez() {
        guard !ud.bool(forKey: "loginDecidido") else { return }
        ud.set(true, forKey: "loginDecidido")
        if !Login.ligado { try? Login.definir(true) }
    }

    func procurarAtualizacao(manual: Bool) {
        guard !procurando else { return }
        procurando = true
        if manual { info = "Procurando versão nova…" }
        Atualizacao.procurar { r in
            DispatchQueue.main.async { principal { Coruja.shared.terminouProcura(r, manual: manual) } }
        }
    }

    private func terminouProcura(_ r: Atualizacao.Resultado, manual: Bool) {
        procurando = false
        switch r {
        case .emDia: info = manual ? "Você já está na versão mais nova (V\(Coruja.versao))." : nil
        case .falhou(let motivo): info = manual ? motivo : nil
        case .instalou(let versao):
            Aviso.mandar("Coruja atualizada", "Agora você está na versão \(versao).")
            Atualizacao.reabrir()
        }
    }

    /// Saiu do app: o Mac volta a dormir ao fechar a tampa (ninguém fica vigiando a bateria).
    func aoSair() {
        guard autorizado, Sensor.prop("SleepDisabled") == true else { return }
        sudoPmset(false)
    }

    // MARK: O relógio (a cada 3 s)

    func tick() {
        leitura = Sensor.ler()
        uso = Monitor.ler()
        autorizado = Permissao.instalada // percebe se alguém criou ou apagou o arquivo por fora
        cuidarDaBateria()
        cuidarDaPoucaEnergia()
        lerDiscos()
        if painelAberto, gastoesAbertos { medirGastos() }
        lembrarRenovacao()
        if Date().timeIntervalSince(ultimaAnotacao) >= 15 * 60 { // histórico da bateria: anota pra todo mundo, o gráfico é do Pro
            ultimaAnotacao = Date()
            Historico.anotar(leitura, uso)
        }
        if leitura.tampaFechada != ultimaTampa { tampaMudou(fechada: leitura.tampaFechada) }
        if let s = segurarAte, s > Date() { return } // acabou de mandar dormir: não atrapalha

        let vivo = alvo.map { Proc.vivo($0.pid) } ?? false
        if modo == .tempo, (prazo ?? .distantPast) <= Date() {
            encerrar("Acabou o tempo que você deu. Fui dormir.")
        } else if modo == .processo, !vivo {
            encerrar("“\(alvo?.nome ?? "O processo")” terminou. Fui dormir.")
        }

        let d = Self.decidir(modo: modo, naTomada: leitura.naTomada, bateria: leitura.bateria,
                             bateriaMin: bateriaMin, calor: leitura.calor, guardaCalor: guardaCalor,
                             agora: Date(), prazo: prazo, alvoVivo: vivo)
        if let t = d.trava, t != trava, leitura.tampaFechada { Aviso.mandar("Coruja deixou o Mac dormir", t) }
        trava = d.trava
        if d.acordado != leitura.sonoDesligado {
            let segurava = leitura.sonoDesligado
            aplicar(d.acordado)
            // A tampa já estava fechada: só religar o sono não basta, tem que mandar dormir.
            if segurava, !leitura.sonoDesligado, leitura.tampaFechada, !nativo { dormirAgora() }
        }
        pendente = d.acordado != leitura.sonoDesligado
    }

    /// A regra inteira numa função pura: o modo diz se quer ficar acordado, as proteções podem vetar.
    nonisolated static func decidir(modo: Modo, naTomada: Bool, bateria: Int?, bateriaMin: Int,
                                    calor: ProcessInfo.ThermalState, guardaCalor: Bool,
                                    agora: Date, prazo: Date?, alvoVivo: Bool) -> (acordado: Bool, trava: String?) {
        let quer: Bool
        switch modo {
        case .dormir: quer = false
        case .acordado: quer = true
        case .tomada: quer = naTomada
        case .tempo: quer = (prazo ?? .distantPast) > agora
        case .processo: quer = alvoVivo
        }
        guard quer else { return (false, nil) }
        if !naTomada, let b = bateria, b <= bateriaMin {
            return (false, "Bateria em \(b)%: deixei o Mac dormir pra não apagar de vez.")
        }
        if guardaCalor, calor == .serious || calor == .critical {
            return (false, "O Mac esquentou demais: deixei dormir pra esfriar.")
        }
        return (true, nil)
    }

    // MARK: Cuidados com a bateria

    private func cuidarDaBateria() {
        let agora = Date()
        if leitura.naTomada, (leitura.bateria ?? 0) >= 99 { cheiaDesde = cheiaDesde ?? agora } else { cheiaDesde = nil }
        let novos = Self.cuidados(nivel: leitura.bateria, naTomada: leitura.naTomada, carregando: uso.carregando,
                                  temp: uso.tempBateria, capacidade: uso.capacidadeBateria, ciclos: uso.ciclos,
                                  ciclosProjeto: uso.ciclosProjeto, cheiaHa: cheiaDesde.map { agora.timeIntervalSince($0) } ?? 0,
                                  amperagem: uso.amperagem, carregadorW: leitura.carregadorW)
        if avisosBateria { // notificação no máximo a cada 6 h por tipo, pra não virar chatice
            for c in novos where c.avisar && agora.timeIntervalSince(avisadoEm[c.id] ?? .distantPast) > 6 * 3600 {
                avisadoEm[c.id] = agora
                Aviso.mandar("Cuidado com a bateria", c.texto)
            }
        }
        if novos != cuidados { cuidados = novos }
    }

    /// O que vicia bateria de lítio: calor, ficar sempre em 100% e chegar perto de zero. Função pura, testada no --teste.
    nonisolated static func cuidados(nivel: Int?, naTomada: Bool, carregando: Bool, temp: Double?, capacidade: Double?,
                                     ciclos: Int?, ciclosProjeto: Int, cheiaHa: TimeInterval,
                                     amperagem: Int? = nil, carregadorW: Int? = nil) -> [Cuidado] {
        var c: [Cuidado] = []
        if naTomada, !carregando, let a = amperagem, a < -100 {
            c.append(Cuidado(id: "carregador-fraco", texto: "Está na tomada, mas a bateria está descendo: o carregador\(carregadorW.map { " de \($0) W" } ?? "") não dá conta do que o Mac está fazendo. Use um mais forte ou feche o que estiver pesado.", avisar: true))
        }
        if let t = temp, carregando, t >= 38 {
            c.append(Cuidado(id: "quente-carregando", texto: "Bateria a \(Int(t.rounded())) °C carregando. Calor é o que mais vicia bateria: deixe o Mac num lugar ventilado, longe de cama, colo ou sol.", avisar: true))
        } else if let t = temp, t >= 42 {
            c.append(Cuidado(id: "quente", texto: "Bateria a \(Int(t.rounded())) °C. Ela sofre com calor: evite sol, carro fechado e cobertor.", avisar: true))
        }
        if naTomada, cheiaHa >= 6 * 3600 {
            c.append(Cuidado(id: "cheia", texto: "Faz \(Int(cheiaHa / 3600)) h que a bateria está em 100% na tomada. Ficar sempre cheia cansa a bateria: deixe o Carregamento Otimizado ligado (Ajustes do Sistema > Bateria) ou tire da tomada de vez em quando.", avisar: true))
        }
        if !naTomada, let n = nivel, n <= 10 {
            c.append(Cuidado(id: "quase-zero", texto: "Bateria em \(n)%. Chegar perto de zero com frequência vicia a bateria: tente carregar antes dos 20%.", avisar: true))
        }
        if let cap = capacidade, cap < 80 {
            c.append(Cuidado(id: "gasta", texto: "A bateria guarda \(Int(cap.rounded(.up)))% do que guardava nova. Abaixo de 80% a Apple recomenda trocar.", avisar: false))
        } else if let ci = ciclos, ci >= ciclosProjeto * 9 / 10 {
            c.append(Cuidado(id: "ciclos", texto: "\(ci) ciclos de carga, perto dos \(ciclosProjeto) pra que ela foi feita. É normal ela ir segurando menos.", avisar: false))
        }
        return c
    }

    // MARK: Tampa e sono

    func tampaMudou(fechada: Bool) {
        guard fechada != ultimaTampa else { return }
        ultimaTampa = fechada
        leitura = Sensor.ler()
        if fechada {
            sessao = Sessao(fechou: Date(), bateriaAntes: leitura.bateria)
            if leitura.sonoDesligado, !nativo {
                if travarAoFechar { Tela.travar() }
                if piar { Som.piar() }
            }
        } else if var s = sessao {
            s.abriu = Date()
            s.bateriaDepois = leitura.bateria
            sessao = nil
            diario = Array(([s] + diario).prefix(20))
            if let dados = try? JSONEncoder().encode(diario) { ud.set(dados, forKey: "diario") }
            if s.duracao >= 120 { Aviso.mandar("Tampa aberta", s.resumoAviso) }
        }
    }

    func vaiDormir() {
        if sessao == nil, Sensor.prop("AppleClamshellState") == true {
            sessao = Sessao(fechou: Date(), bateriaAntes: leitura.bateria)
            ultimaTampa = true
        }
        sessao?.dormiu = true
    }

    func acordou() {
        segurarAte = nil
        ultimaTentativa = nil
        tick()
    }

    // MARK: Miúdos

    private func definir(_ m: Modo) {
        modo = m
        if m != .tempo { prazo = nil }
        if m != .processo { alvo = nil }
        // Tempo e processo não sobrevivem a um reinício (o prazo vence, o pid muda): volta pro normal.
        ud.set(m == .tempo || m == .processo ? Modo.dormir.rawValue : m.rawValue, forKey: "modo")
    }

    private func aplicarAgora() {
        erro = nil
        ultimaTentativa = nil
        segurarAte = nil
        tick()
        if pendente, !autorizado { autorizar() } // só pede senha quando você clicou em algo
    }

    private func aplicar(_ desligarSono: Bool) {
        guard autorizado else { return }
        if let u = ultimaTentativa, u.valor == desligarSono, Date().timeIntervalSince(u.quando) < 30 { return }
        ultimaTentativa = (desligarSono, Date())
        let r = sudoPmset(desligarSono)
        erro = r.ok ? nil : "Não consegui mexer no sono: \(r.saida.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    @discardableResult
    private func sudoPmset(_ desligarSono: Bool) -> (ok: Bool, saida: String) {
        let r = Shell.rodar("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", desligarSono ? "1" : "0"])
        if r.ok { leitura.sonoDesligado = desligarSono }
        return r
    }

    private func dormirAgora() {
        segurarAte = Date() + 20
        Shell.rodar("/usr/bin/pmset", ["sleepnow"])
    }

    private func encerrar(_ motivo: String) {
        definir(.dormir)
        Aviso.mandar("Coruja foi dormir", motivo)
    }

    private func cafe() {
        if cafezinho, cafeID == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Coruja SBRLogic: cafezinho" as CFString, &cafeID)
        } else if !cafezinho, cafeID != 0 {
            IOPMAssertionRelease(cafeID)
            cafeID = 0
        }
    }

    nonisolated static func iconeBateria(_ n: Int) -> String {
        switch n {
        case 88...: "battery.100" // nomes antigos: existem do macOS 12 ao atual
        case 63...: "battery.75"
        case 38...: "battery.50"
        case 13...: "battery.25"
        default: "battery.0"
        }
    }

    /// "1.0" vira "1", "1.1" fica "1.1".
    nonisolated static var versao: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return v.hasSuffix(".0") ? String(v.dropLast(2)) : v
    }

    nonisolated static func textoCalor(_ t: ProcessInfo.ThermalState) -> String {
        switch t {
        case .nominal: "Fresco"
        case .fair: "Morno"
        case .serious: "Quente"
        case .critical: "Pelando"
        @unknown default: "?"
        }
    }
}

// MARK: - Sensores

struct Leitura {
    var tampaExiste = false
    var tampaFechada = false
    var sonoDesligado = false
    var naTomada = true
    var bateria: Int?
    var minutosRestantes: Int? // na bateria
    var minutosParaEncher: Int? // carregando
    var carregadorW: Int?
    var poucaEnergia = false // Modo Pouca Energia ligado agora
    var calor: ProcessInfo.ThermalState = .nominal
    var monitorExterno = false
}

enum Sensor {
    static let raiz = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))

    static func prop(_ nome: String) -> Bool? {
        IORegistryEntryCreateCFProperty(raiz, nome as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    @MainActor static func ler() -> Leitura {
        var l = Leitura()
        let tampa = prop("AppleClamshellState")
        l.tampaExiste = tampa != nil
        l.tampaFechada = tampa ?? false
        l.sonoDesligado = prop("SleepDisabled") ?? false // o mesmo valor que o `pmset -g` mostra
        energia(&l)
        l.poucaEnergia = ProcessInfo.processInfo.isLowPowerModeEnabled
        l.calor = ProcessInfo.processInfo.thermalState
        l.monitorExterno = NSScreen.screens.contains { tela in
            guard let n = tela.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(n.uint32Value) == 0
        }
        return l
    }

    /// Tomada ou bateria, carga, tempo restante e potência do carregador.
    static func energia(_ l: inout Leitura) {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        l.naTomada = (IOPSGetProvidingPowerSourceType(snap)?.takeUnretainedValue() as String?) != kIOPMBatteryPowerKey
        let lista = (IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [AnyObject]) ?? []
        for ps in lista {
            guard let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let atual = d[kIOPSCurrentCapacityKey] as? Int,
                  let maximo = d[kIOPSMaxCapacityKey] as? Int, maximo > 0 else { continue }
            l.bateria = atual * 100 / maximo
            // -1 quer dizer que o macOS ainda está calculando
            l.minutosRestantes = (d[kIOPSTimeToEmptyKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
            l.minutosParaEncher = (d[kIOPSTimeToFullChargeKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        }
        if l.naTomada, let a = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            l.carregadorW = a[kIOPSPowerAdapterWattsKey] as? Int
        }
    }
}

// MARK: - Mini monitor (CPU, memória, disco, rede e temperatura)

struct Uso {
    var cpu: Double? // 0 a 1
    var memoriaUsada: Double? // bytes
    var memoriaTotal = Double(ProcessInfo.processInfo.physicalMemory)
    var discoLivre: Double?
    var discoTotal: Double?
    var discoLe = 0.0 // bytes por segundo
    var discoGrava = 0.0
    var redeDesce = 0.0
    var redeSobe = 0.0
    var temperatura: Double? // °C, quando o Mac deixa ler
    // saúde da bateria
    var capacidadeBateria: Double? // % do que ela guardava nova (a "Capacidade Máxima" dos Ajustes)
    var ciclos: Int?
    var ciclosProjeto = 1000
    var tempBateria: Double? // °C
    var carregando = false
    var amperagem: Int? // mA; negativo = a bateria está descarregando
}

/// Um cuidado com a bateria que vale mostrar agora. `avisar` = vira notificação, não só aparece no painel.
struct Cuidado: Identifiable, Equatable {
    let id: String
    let texto: String
    let avisar: Bool
}

@MainActor
enum Monitor {
    private static let host = mach_host_self()
    private static var cpuAntes: [UInt32]?
    private static var antes: (disco: (UInt64, UInt64), rede: (UInt64, UInt64), quando: Date)?

    static func ler() -> Uso {
        var u = Uso()
        u.cpu = cpu()
        u.memoriaUsada = memoriaUsada()
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                                             .volumeTotalCapacityKey])
        u.discoLivre = volume?.volumeAvailableCapacityForImportantUsage.map(Double.init)
        u.discoTotal = volume?.volumeTotalCapacity.map(Double.init)
        let agora = Date(), disco = discoBytes(), rede = redeBytes()
        if let a = antes {
            let dt = max(0.5, agora.timeIntervalSince(a.quando))
            func taxa(_ novo: UInt64, _ velho: UInt64) -> Double { novo >= velho ? Double(novo - velho) / dt : 0 }
            u.discoLe = taxa(disco.0, a.disco.0)
            u.discoGrava = taxa(disco.1, a.disco.1)
            u.redeDesce = taxa(rede.0, a.rede.0)
            u.redeSobe = taxa(rede.1, a.rede.1)
        }
        antes = (disco, rede, agora)
        u.temperatura = temperatura()
        bateria(&u)
        return u
    }

    /// Capacidade de hoje sobre a de fábrica (é a conta dos Ajustes do Sistema), ciclos e temperatura.
    /// Os nomes mudam entre versões do macOS e entre Intel e Apple Silicon: procura em BatteryData e no topo.
    private static func bateria(_ u: inout Uso) {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard s != 0 else { return } // Mac de mesa
        defer { IOObjectRelease(s) }
        func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        let dados = prop("BatteryData") as? [String: Any] ?? [:]
        func num(_ k: String) -> Double? { ((dados[k] ?? prop(k)) as? NSNumber)?.doubleValue }
        if let fabrica = num("DesignCapacity"), fabrica > 0, let hoje = num("NominalChargeCapacity") ?? num("AppleRawMaxCapacity") {
            u.capacidadeBateria = min(100, hoje / fabrica * 100)
        }
        u.ciclos = (prop("CycleCount") as? NSNumber)?.intValue
        u.ciclosProjeto = (prop("DesignCycleCount9C") as? NSNumber)?.intValue ?? 1000
        u.carregando = prop("IsCharging") as? Bool ?? false
        u.amperagem = (prop("Amperage") as? NSNumber)?.intValue
        u.tempBateria = termometros?.bateria.flatMap(graus) ?? num("Temperature").map { $0 / 100 }
    }

    /// Fração do tempo de CPU ocupado desde a última leitura, todos os núcleos juntos.
    private static func cpu() -> Double? {
        var info = host_cpu_load_info()
        var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let agora = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3] // usuário, sistema, ocioso, nice
        defer { cpuAntes = agora }
        guard let a = cpuAntes else { return nil }
        let d = zip(agora, a).map { Double($0 &- $1) }
        let total = d.reduce(0, +)
        return total > 0 ? (total - d[2]) / total : nil
    }

    /// O "Memória usada" do Monitor de Atividade: memória dos apps + fixa + comprimida.
    private static func memoriaUsada() -> Double? {
        var vm = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let paginas = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count)
            + Double(vm.compressor_page_count)
        return paginas * Double(vm_kernel_page_size)
    }

    private static func discoBytes() -> (UInt64, UInt64) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS
        else { return (0, 0) }
        defer { IOObjectRelease(it) }
        var le: UInt64 = 0, grava: UInt64 = 0
        var s = IOIteratorNext(it)
        while s != 0 {
            if let st = IORegistryEntryCreateCFProperty(s, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                le += (st["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                grava += (st["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(s)
            s = IOIteratorNext(it)
        }
        return (le, grava)
    }

    /// Bytes nas interfaces físicas (en0, en1…). VPN e afins ficam de fora pra não contar em dobro.
    private static func redeBytes() -> (UInt64, UInt64) {
        var lista: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&lista) == 0, let primeira = lista else { return (0, 0) }
        defer { freeifaddrs(lista) }
        var desce: UInt64 = 0, sobe: UInt64 = 0
        for p in sequence(first: primeira, next: { $0.pointee.ifa_next }) {
            let ifa = p.pointee
            guard let endereco = ifa.ifa_addr, endereco.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: ifa.ifa_name).hasPrefix("en"),
                  let dados = ifa.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            desce += UInt64(dados.pointee.ifi_ibytes)
            sobe += UInt64(dados.pointee.ifi_obytes)
        }
        return (desce, sobe)
    }

    // Temperatura: a Apple não tem API pública. Estes sensores HID do IOKit são o que apps como o Stats usam.
    // Se um dia sumirem, fica nil e a coruja mostra só o estado térmico (Fresco, Morno...).
    private typealias CriarCliente = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Filtrar = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Servicos = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Propriedade = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias Evento = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Valor = @convention(c) (AnyObject, Int32) -> Double

    private static let termometros: (cliente: AnyObject, nucleos: [AnyObject], bateria: AnyObject?, evento: Evento, valor: Valor)? = {
        guard let h = dlopen(nil, RTLD_NOW),
              let criar = dlsym(h, "IOHIDEventSystemClientCreate"), let filtrar = dlsym(h, "IOHIDEventSystemClientSetMatching"),
              let servicos = dlsym(h, "IOHIDEventSystemClientCopyServices"),
              let propriedade = dlsym(h, "IOHIDServiceClientCopyProperty"),
              let evento = dlsym(h, "IOHIDServiceClientCopyEvent"), let valor = dlsym(h, "IOHIDEventGetFloatValue"),
              let cliente = unsafeBitCast(criar, to: CriarCliente.self)(kCFAllocatorDefault)?.takeRetainedValue()
        else { return nil }
        _ = unsafeBitCast(filtrar, to: Filtrar.self)(cliente, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        guard let todos = unsafeBitCast(servicos, to: Servicos.self)(cliente)?.takeRetainedValue() as? [AnyObject]
        else { return nil }
        let nome = unsafeBitCast(propriedade, to: Propriedade.self)
        let produto = { (s: AnyObject) in (nome(s, "Product" as CFString)?.takeRetainedValue() as? String) ?? "" }
        // "tdie" são os núcleos do processador (sem eles, usa todos); "gas gauge battery" é a bateria
        let nucleos = todos.filter { produto($0).contains("tdie") }
        let bateria = todos.first { produto($0).localizedCaseInsensitiveContains("battery") }
        guard !todos.isEmpty else { return nil }
        return (cliente, nucleos.isEmpty ? todos : nucleos, bateria,
                unsafeBitCast(evento, to: Evento.self), unsafeBitCast(valor, to: Valor.self))
    }()

    private static func graus(_ sensor: AnyObject) -> Double? {
        guard let t = termometros, let e = t.evento(sensor, 15, 0, 0)?.takeRetainedValue() else { return nil } // 15 = temperatura
        let v = t.valor(e, 15 << 16)
        return (1.0...130.0).contains(v) ? v : nil
    }

    private static func temperatura() -> Double? {
        let g = termometros?.nucleos.compactMap(graus) ?? []
        return g.isEmpty ? nil : g.reduce(0, +) / Double(g.count)
    }
}

/// Avisa na hora que a tampa abre ou fecha (mensagem kIOPMMessageClamshellStateChange do kernel).
enum Tampa {
    nonisolated(unsafe) private static var aoMudar: (@MainActor (Bool) -> Void)?
    nonisolated(unsafe) private static var inscricao: io_object_t = 0

    static func observar(_ f: @escaping @MainActor (Bool) -> Void) {
        aoMudar = f
        guard let porta = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(porta, .main)
        IOServiceAddInterestNotification(porta, Sensor.raiz, kIOGeneralInterest, { _, _, tipo, arg in
            guard tipo == 0xE003_4100 else { return } // iokit_family_msg(sub_iokit_powermanagement, 0x100)
            let fechada = UInt(bitPattern: arg) & 1 != 0
            principal { Tampa.aoMudar?(fechada) }
        }, nil, &inscricao)
    }
}

// MARK: - Processos, diário, permissão e afins

struct Proc: Identifiable, Equatable {
    let pid: Int32
    let nome: String
    let cpu: Double
    var id: Int32 { pid }

    static func vivo(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

    /// Seus processos que mais comem CPU agora (o trabalho longo quase sempre está aqui).
    @MainActor static func pesados() -> [Proc] {
        let saida = Shell.rodar("/bin/ps", ["-U", String(getuid()), "-o", "pid=,pcpu=,args=", "-r"]).saida
        var lista: [Proc] = []
        for linha in saida.split(separator: "\n") {
            let c = linha.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard c.count == 3, let pid = Int32(c[0]), pid != getpid(),
                  let cpu = Double(c[1].replacingOccurrences(of: ",", with: ".")) else { continue }
            let nome = NSRunningApplication(processIdentifier: pid)?.localizedName ?? nomeAmigavel(String(c[2]))
            if ignorar.contains(nome) || lista.contains(where: { $0.nome == nome }) { continue }
            lista.append(Proc(pid: pid, nome: nome, cpu: cpu))
            if lista.count == 6 { break }
        }
        return lista
    }

    static let ignorar: Set<String> = ["ps", "Coruja", "WindowServer", "launchd", "mds_stores", "mdworker_shared",
                                       "Finder", "Dock", "SystemUIServer", "ControlCenter"]
    static let interpretadores: Set<String> = ["python", "Python", "node", "ruby", "perl", "bash", "zsh", "sh",
                                               "java", "uv", "uvx", "npx", "deno", "bun"]

    /// "/x/.venv/bin/python3.12 /x/.venv/bin/dbt run --select y" → "dbt run"
    static func nomeAmigavel(_ args: String) -> String {
        let partes = args.split(separator: " ").map(String.init)
        guard let primeiro = partes.first else { return args }
        var nome = (primeiro as NSString).lastPathComponent
        let base = nome.replacingOccurrences(of: #"[\d.]+$"#, with: "", options: .regularExpression)
        if interpretadores.contains(base), let i = partes.indices.dropFirst().first(where: { !partes[$0].hasPrefix("-") }) {
            nome = (partes[i] as NSString).lastPathComponent
            if i + 1 < partes.count, !partes[i + 1].hasPrefix("-") { nome += " " + partes[i + 1] }
        }
        return String(nome.prefix(30))
    }
}

/// Um app e quanto de energia ele está puxando agora.
struct Gastao: Identifiable {
    let nome: String
    let energia: Double
    var id: String { nome }
}

/// Quem está gastando bateria: a coluna POWER do `top`, a mesma ideia da aba Energia do Monitor de Atividade.
enum Gastos {
    /// Leva uns 2 s (o `top` precisa de duas amostras): rode fora da fila principal.
    static func ler() -> [Gastao] {
        let top = Shell.rodar("/usr/bin/top", ["-l", "2", "-s", "1", "-n", "20", "-o", "power", "-stats", "pid,power"]).saida
        guard let ultima = top.components(separatedBy: "PID").last else { return [] } // a segunda amostra
        var porPid: [Int32: Double] = [:]
        for linha in ultima.split(separator: "\n").dropFirst() {
            let c = linha.split(separator: " ", omittingEmptySubsequences: true)
            guard c.count >= 2, let pid = Int32(c[0]),
                  let p = Double(c[1].replacingOccurrences(of: ",", with: ".")), p > 0 else { continue }
            porPid[pid] = p
        }
        guard !porPid.isEmpty else { return [] }
        var caminhos: [Int32: String] = [:]
        for linha in Shell.rodar("/bin/ps", ["-axo", "pid=,comm="]).saida.split(separator: "\n") {
            let c = linha.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            if c.count == 2, let pid = Int32(c[0]), porPid[pid] != nil { caminhos[pid] = String(c[1]) }
        }
        var porApp: [String: Double] = [:]
        for (pid, p) in porPid {
            guard let caminho = caminhos[pid], let nome = nomeDoApp(caminho) else { continue }
            porApp[nome, default: 0] += p
        }
        return porApp.map { Gastao(nome: $0.key, energia: $0.value) }.sorted { $0.energia > $1.energia }.prefix(4).map { $0 }
    }

    private static let ignorar: Set<String> = ["kernel_task", "top", "ps", "Coruja SBRLogic"]
    private static let apelidos = ["WindowServer": "Tela e janelas", "mds_stores": "Spotlight indexando",
                                   "mdworker_shared": "Spotlight indexando", "backupd": "Time Machine",
                                   "softwareupdated": "Atualização do macOS", "photoanalysisd": "Fotos analisando",
                                   "cloudd": "iCloud", "bird": "iCloud", "coreaudiod": "Som"]

    /// ".../Google Chrome.app/.../Google Chrome Helper.app/..." vira "Google Chrome": ajudante conta como o app.
    static func nomeDoApp(_ caminho: String) -> String? {
        let nome: String
        if let r = caminho.range(of: ".app/") ?? (caminho.hasSuffix(".app") ? caminho.range(of: ".app", options: .backwards) : nil) {
            nome = (String(caminho[..<r.lowerBound]) as NSString).lastPathComponent
        } else {
            nome = (caminho as NSString).lastPathComponent
        }
        guard !nome.isEmpty, !ignorar.contains(nome) else { return nil }
        if let apelido = apelidos[nome] { return apelido }
        // drivers e serviços do sistema têm nome de máquina: traduz o que dá e agrupa o resto
        if nome.contains("WLAN") || nome.contains("AirPort") { return "Wi-Fi" }
        if nome.localizedCaseInsensitiveContains("bluetooth") { return "Bluetooth" }
        if nome.hasPrefix("com.apple.") { return "macOS (sistema)" }
        return nome
    }
}

/// Uma vez que a tampa fechou e abriu.
struct Sessao: Codable, Identifiable {
    var fechou: Date
    var abriu: Date?
    var bateriaAntes: Int?
    var bateriaDepois: Int?
    var dormiu = false
    var id: Date { fechou }
    var duracao: TimeInterval { (abriu ?? Date()).timeIntervalSince(fechou) }

    private var bateria: String? {
        guard let a = bateriaAntes, let d = bateriaDepois else { return nil }
        return a == d ? "bateria igual" : "\(a)% → \(d)%"
    }

    var resumo: String {
        ([Fmt.quando(fechou), Fmt.duracao(duracao), bateria].compactMap { $0 } + [dormiu ? "dormiu" : "ficou acordado"])
            .joined(separator: " · ")
    }

    var resumoAviso: String {
        (["Ficou \(Fmt.duracao(duracao)) fechada", bateria].compactMap { $0 } + [dormiu ? "dormiu" : "ficou acordado"])
            .joined(separator: " · ")
    }
}

/// A única coisa que precisa de root é `pmset disablesleep`. Libera só esse comando, sem senha, pro seu usuário.
enum Permissao {
    static let arquivo = "/private/etc/sudoers.d/coruja"
    static var instalada: Bool { FileManager.default.fileExists(atPath: arquivo) }

    static func instalar() -> Bool {
        let usuario = NSUserName()
        guard usuario.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return false }
        // Sono (tampa) e Modo Pouca Energia. Só esses argumentos exatos: qualquer outro pmset continua pedindo senha.
        let comandos = ["-a disablesleep 0", "-a disablesleep 1", "-a lowpowermode 0", "-a lowpowermode 1",
                        "-b lowpowermode 1", "-c lowpowermode 0"]
        let regra = "\(usuario) ALL=(root) NOPASSWD: " + comandos.map { "/usr/bin/pmset \($0)" }.joined(separator: ", ")
        let sh = """
        t=$(/usr/bin/mktemp) && printf '%s\\n' '\(regra)' > "$t" && /usr/sbin/visudo -cf "$t" >/dev/null \
        && /usr/bin/install -m 0440 -o root -g wheel "$t" \(arquivo); s=$?; /bin/rm -f "$t"; exit $s
        """
        return admin(sh, aviso: "A Coruja SBRLogic quer liberar pro seu usuário só os comandos do pmset de sono e de Modo Pouca Energia. Nada além disso.")
    }

    static func remover() -> Bool {
        admin("/bin/rm -f \(arquivo); /usr/bin/pmset -a disablesleep 0",
              aviso: "A Coruja SBRLogic vai apagar a autorização e devolver o sono normal do Mac.")
    }

    /// Pede a senha de admin na janela padrão do macOS (quem digita é você).
    private static func admin(_ sh: String, aviso: String) -> Bool {
        let script = "do shell script \(aspas(sh)) with prompt \(aspas(aviso)) with administrator privileges"
        return Shell.rodar("/usr/bin/osascript", ["-e", script]).ok
    }

    private static func aspas(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

enum Shell {
    @discardableResult
    static func rodar(_ programa: String, _ args: [String]) -> (ok: Bool, saida: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: programa)
        p.arguments = args
        let cano = Pipe()
        p.standardOutput = cano
        p.standardError = cano
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let dados = cano.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: dados, as: UTF8.self))
    }
}

enum Tela {
    private typealias Trava = @convention(c) () -> Int32
    private static let trava: Trava? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let f = dlsym(h, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(f, to: Trava.self)
    }()

    static var travaDisponivel: Bool { trava != nil }

    /// Tranca a sessão na hora (o mesmo que ⌃⌘Q).
    static func travar() {
        if let trava { _ = trava() } else { Shell.rodar("/usr/bin/pmset", ["displaysleepnow"]) }
    }
}

/// "Hu-huuu": piado de coruja sintetizado na hora, sem arquivo de som.
enum Som {
    @MainActor private static var tocando: NSSound?

    @MainActor static func piar() {
        tocando = NSSound(data: wav())
        tocando?.play()
    }

    static func wav() -> Data {
        let taxa = 44_100.0
        var amostras: [Int16] = []
        func hu(_ duracao: Double, de f0: Double, para f1: Double, volume: Double) {
            let n = Int(duracao * taxa)
            var fase = 0.0
            for i in 0..<n {
                let t = Double(i) / Double(n)
                fase += 2 * .pi * (f0 + (f1 - f0) * t) / taxa
                let envelope = pow(sin(.pi * t), 2)
                let v = (sin(fase) + 0.3 * sin(2 * fase) + 0.1 * sin(3 * fase)) * envelope * volume
                amostras.append(Int16(max(-1, min(1, v)) * 32_000))
            }
        }
        hu(0.16, de: 370, para: 410, volume: 0.30)
        amostras += [Int16](repeating: 0, count: Int(0.08 * taxa))
        hu(0.45, de: 420, para: 340, volume: 0.42)

        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(amostras.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(44_100); u32(88_200); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        amostras.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}

/// Abrir junto com o Mac: SMAppService do macOS 13 em diante; no 12, um LaunchAgent que abre o app pelo identificador.
enum Login {
    private static var agente: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/local.coruja.app.plist")
    }

    static var ligado: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return FileManager.default.fileExists(atPath: agente.path)
    }

    static func definir(_ ligar: Bool) throws {
        if #available(macOS 13.0, *) {
            if ligar { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return
        }
        if ligar {
            try FileManager.default.createDirectory(at: agente.deletingLastPathComponent(), withIntermediateDirectories: true)
            let plist: NSDictionary = ["Label": "local.coruja.app", "RunAtLoad": true,
                                       "ProgramArguments": ["/usr/bin/open", "-b", Bundle.main.bundleIdentifier ?? "local.coruja.app"]]
            try plist.write(to: agente)
        } else if FileManager.default.fileExists(atPath: agente.path) {
            try FileManager.default.removeItem(at: agente)
        }
    }
}

/// Atualização automática: confere o coruja.json da release mais nova no GitHub, baixa o .zip,
/// confere a assinatura Ed25519 e troca o app no lugar. Só instala o que foi assinado com a chave
/// privada de quem publica, que fica no Keychain desse Mac (nunca no repositório).
enum Atualizacao {
    enum Resultado { case emDia, instalou(String), falhou(String) }
    private struct Manifesto: Decodable { let versao: String; let build: Int; let zip: URL; let assinatura: String }
    private struct Falha: LocalizedError {
        let errorDescription: String?
        init(_ texto: String) { errorDescription = texto }
    }

    static let chavePublica = "LCaS0i+wYoATGbWFz7LleT8UsoZtQ8bAZT/6IuFx+AY="

    static var endereco: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "CorujaAtualizacoes") as? String).flatMap(URL.init(string:))
    }

    static var buildAtual: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }

    /// Tudo fora da fila principal; `fim` é chamado de uma fila qualquer.
    static func procurar(_ fim: @escaping (Resultado) -> Void) {
        guard let endereco else { return fim(.falhou("Este build não tem endereço de atualização.")) }
        let pedido = URLRequest(url: endereco, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        URLSession.shared.dataTask(with: pedido) { dados, resposta, _ in
            guard (resposta as? HTTPURLResponse)?.statusCode == 200, let dados,
                  let m = try? JSONDecoder().decode(Manifesto.self, from: dados)
            else { return fim(.falhou("Não consegui ver se tem versão nova. Tento de novo amanhã.")) }
            guard m.build > buildAtual else { return fim(.emDia) }
            URLSession.shared.dataTask(with: m.zip) { zip, resposta, _ in
                guard (resposta as? HTTPURLResponse)?.statusCode == 200, let zip
                else { return fim(.falhou("Não consegui baixar a versão \(m.versao).")) }
                guard assinaturaValida(zip, m.assinatura)
                else { return fim(.falhou("A versão \(m.versao) veio com assinatura inválida. Não instalei.")) }
                do {
                    try instalar(zip, build: m.build)
                    fim(.instalou(m.versao))
                } catch {
                    fim(.falhou("Baixei a versão \(m.versao), mas não consegui instalar: \(error.localizedDescription)"))
                }
            }.resume()
        }.resume()
    }

    static func assinaturaValida(_ dados: Data, _ assinatura: String, chave: String = chavePublica) -> Bool {
        guard let bruta = Data(base64Encoded: chave), let publica = try? Curve25519.Signing.PublicKey(rawRepresentation: bruta),
              let a = Data(base64Encoded: assinatura) else { return false }
        return publica.isValidSignature(a, for: dados)
    }

    private static func instalar(_ zip: Data, build: Int) throws {
        let fm = FileManager.default
        let pasta = fm.temporaryDirectory.appendingPathComponent("coruja-\(UUID().uuidString)")
        try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("nova.zip")
        try zip.write(to: arquivo)
        guard Shell.rodar("/usr/bin/ditto", ["-x", "-k", arquivo.path, pasta.path]).ok,
              let nova = try fm.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: nova.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              Int(info["CFBundleVersion"] as? String ?? "") == build
        else { throw Falha("o pacote baixado não é uma Coruja válida") }
        Shell.rodar("/usr/bin/xattr", ["-dr", "com.apple.quarantine", nova.path])
        _ = try fm.replaceItemAt(Bundle.main.bundleURL, withItemAt: nova)
    }

    /// Abre a versão nova assim que esta terminar de sair.
    @MainActor static func reabrir() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Ferramentas de quem publica: criar a chave e assinar o .zip. A chave privada entra e sai pelo
/// stdin/stdout, pra nunca aparecer em argumento de linha de comando.
enum Chave {
    static func nova() { print(Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString()) }

    private static func lerPrivada() -> Curve25519.Signing.PrivateKey? {
        guard let linha = readLine(), let bruta = Data(base64Encoded: linha.trimmingCharacters(in: .whitespaces)) else { return nil }
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: bruta)
    }

    static func publica() -> Int32 {
        guard let k = lerPrivada() else { return 1 }
        print(k.publicKey.rawRepresentation.base64EncodedString())
        return 0
    }

    static func assinar(_ caminho: String) -> Int32 {
        guard let k = lerPrivada(), let dados = FileManager.default.contents(atPath: caminho),
              let assinatura = try? k.signature(for: dados) else { return 1 }
        print(assinatura.base64EncodedString())
        return 0
    }
}

enum Aviso {
    static func mandar(_ titulo: String, _ corpo: String) {
        let centro = UNUserNotificationCenter.current()
        centro.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let conteudo = UNMutableNotificationContent()
            conteudo.title = titulo
            conteudo.body = corpo
            centro.add(UNNotificationRequest(identifier: UUID().uuidString, content: conteudo, trigger: nil))
        }
    }
}

enum Fmt {
    static func duracao(_ s: TimeInterval) -> String {
        let seg = max(0, s)
        let m = Int(seg / 60)
        if m < 1 { return "\(Int(seg))s" }
        if m < 60 { return "\(m) min" }
        return String(format: "%dh%02d", m / 60, m % 60)
    }

    static func hora(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func data(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .omitted) }

    static func bytes(_ b: Double) -> String { // "451 GB" em vez de "451,21 GB"
        b >= 100e9 ? "\(Int((b / 1e9).rounded())) GB" : ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file)
    }

    static func taxa(_ b: Double) -> String { b < 1024 ? "0 KB/s" : bytes(b) + "/s" }

    /// "11,2 de 16 GB", em GB de 1024 como o Monitor de Atividade.
    static func memoria(_ usada: Double?, de total: Double) -> String {
        guard let usada else { return "…" }
        let gb = 1_073_741_824.0
        return "\((usada / gb).formatted(.number.precision(.fractionLength(1)))) de \(Int((total / gb).rounded())) GB"
    }

    static func quando(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "hoje \(hora(d))" }
        if cal.isDateInYesterday(d) { return "ontem \(hora(d))" }
        return d.formatted(.dateTime.day().month(.twoDigits)) + " \(hora(d))"
    }
}

// MARK: - Painel (abre ao clicar na coruja da barra)

struct Painel: View {
    @ObservedObject var c: Coruja
    var naJanela = false // dentro da janela grande não precisa do botão de expandir

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            cabecalho
            if !c.autorizado { autorizacao }
            if let erro = c.erro {
                Text(erro).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if let info = c.info {
                Text(info).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 4) { ForEach(Modo.allCases) { linha($0) } }
            situacao
            maquina
            secaoEnergia
            if c.uso.capacidadeBateria != nil || c.uso.ciclos != nil { saudeBateria }
            Divider()
            opcoes
            if !c.diario.isEmpty {
                Divider()
                diario
            }
            Divider()
            rodape
        }
        .padding(14)
        .frame(width: 330)
    }

    private var cabecalho: some View {
        HStack(alignment: .top, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 0.15)) { agora in // pisca a cada 4,5 s
                let piscando = agora.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.5) < 0.15
                Image(nsImage: Desenho.cabecalho(olhosAbertos: c.acordada && !piscando))
            }
                .frame(width: 46, height: 46)
                .overlay(alignment: .topTrailing) {
                    if !c.acordada {
                        Text("z").font(.system(size: 9, weight: .heavy, design: .rounded)).offset(x: 5, y: 0)
                        Text("z").font(.system(size: 12, weight: .heavy, design: .rounded)).offset(x: 12, y: -9)
                    }
                }
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text("CORUJA SBRLOGIC · V\(Coruja.versao)").font(.system(size: 9.5, weight: .semibold)).tracking(0.8).foregroundStyle(.tertiary)
                Text(c.titulo).font(.system(size: 15, weight: .bold))
                Text(c.frase).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !naJanela {
                Spacer(minLength: 0)
                Button { c.abrirJanela() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.borderless)
                    .help("Abrir a Coruja completa, numa janela grande")
            }
        }
    }

    private var autorizacao: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(c.pendente ? "Preciso da sua autorização pra aplicar" : "Falta uma autorização (é uma vez só)",
                  systemImage: "key.fill")
                .font(.system(size: 12, weight: .semibold))
            Text("Mexer no sono do Mac exige senha de admin. Eu libero pro seu usuário só os comandos do pmset de sono e de Modo Pouca Energia. Dá pra remover depois no menu ⋯.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(c.autorizando ? "Esperando a senha…" : "Autorizar") { c.autorizar() }
                .buttonStyle(.borderedProminent).controlSize(.small).disabled(c.autorizando)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.13)))
    }

    private func linha(_ m: Modo) -> some View {
        let ativo = c.modo == m
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if m == .processo {
                    c.processos = Proc.pesados()
                    c.escolhendo.toggle()
                } else {
                    c.escolhendo = false
                    c.tocou(m)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: m.icone)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ativo ? Color.accentColor : Color.secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.titulo).font(.system(size: 13, weight: .medium))
                        Text(c.detalhe(m)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if ativo { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9)
                    .fill(ativo ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.04)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if m == .tempo, ativo { tempos }
            if m == .processo, c.escolhendo { listaProcessos }
        }
    }

    private var tempos: some View {
        HStack(spacing: 6) {
            ForEach([(30, "30 min"), (60, "1 h"), (120, "2 h"), (240, "4 h")], id: \.0) { minutos, rotulo in
                Button(rotulo) { c.porTempo(TimeInterval(minutos * 60)) }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.leading, 40)
    }

    private var listaProcessos: some View {
        VStack(alignment: .leading, spacing: 3) {
            if c.processos.isEmpty {
                Text("Nenhum processo seu rodando pesado agora.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(c.processos) { p in
                Button {
                    c.vigiar(p)
                    c.escolhendo = false
                } label: {
                    HStack {
                        Text(p.nome).lineLimit(1)
                        Spacer()
                        Text("\(Int(p.cpu.rounded()))% CPU").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 40)
    }

    private var situacao: some View {
        let l = c.leitura
        return HStack(spacing: 6) {
            if let b = l.bateria {
                chip(textoBateria(l, b), l.naTomada ? "powerplug.fill" : Coruja.iconeBateria(b), cor: corBateria(b))
            }
            chip(Coruja.textoCalor(l.calor) + (c.uso.temperatura.map { " · \(Int($0.rounded()))°C" } ?? ""),
                 iconeCalor(l.calor), cor: corCalor(l.calor))
        }
    }

    /// "Bateria 64% · 4h10", "Carregando 87% · 40 min" ou "Tomada · 100%".
    private func textoBateria(_ l: Leitura, _ b: Int) -> String {
        if !l.naTomada { return "Bateria \(b)%" + (l.minutosRestantes.map { " · \(Fmt.duracao(Double($0) * 60))" } ?? "") }
        if c.uso.carregando { return "Carregando \(b)%" + (l.minutosParaEncher.map { " · \(Fmt.duracao(Double($0) * 60))" } ?? "") }
        return "Tomada · \(b)%"
    }

    /// Modo Pouca Energia, carregador e quem está gastando.
    private var secaoEnergia: some View {
        let l = c.leitura
        return VStack(alignment: .leading, spacing: 5) {
            Text("ENERGIA").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(systemName: "leaf.fill").font(.system(size: 11))
                    .foregroundStyle(l.poucaEnergia ? Color.green : Color.secondary).frame(width: 16)
                Text("Pouca energia").font(.system(size: 11.5))
                Text(l.poucaEnergia ? "ligado" : "desligado").font(.system(size: 10.5)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Picker("", selection: Binding(get: { c.poucaEnergia }, set: { c.escolherPoucaEnergia($0) })) {
                    ForEach(PoucaEnergia.allCases) { Text($0.titulo).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
            }
            .help("Modo Pouca Energia do macOS: o Mac fica um pouco mais lento e a bateria dura mais. \"Abaixo de 20%\" é da coruja: liga sozinho quando a bateria cai de 20% e desliga na tomada.")
            if l.naTomada, let w = l.carregadorW {
                medida("Carregador", "powerplug.fill", "\(w) W" + (c.uso.carregando ? " · carregando" : ""))
            }
            DisclosureGroup("Quem está gastando bateria", isExpanded: $c.gastoesAbertos) {
                VStack(alignment: .leading, spacing: 4) {
                    if c.gastoes.isEmpty { Text("Medindo…").foregroundStyle(.secondary) }
                    let maior = max(20, c.gastoes.first?.energia ?? 20)
                    ForEach(c.gastoes) { g in
                        HStack(spacing: 8) {
                            Text(g.nome).lineLimit(1).frame(width: 130, alignment: .leading)
                            barra(g.energia / maior)
                            Spacer(minLength: 4)
                            Text("\(Int(g.energia.rounded()))").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Text("Número maior gasta mais. É a mesma medida da aba Energia do Monitor de Atividade.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
            .font(.system(size: 11))
        }
    }

    /// Barrinha que vai do verde ao vermelho com a fração (ou na `cor` que vier).
    private func barra(_ fracao: Double, cor: Color? = nil) -> some View {
        let f = min(1, max(0, fracao))
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(cor ?? Color(hue: 0.33 * (1 - f), saturation: 0.75, brightness: 0.85))
                    .frame(width: max(4, g.size.width * f))
            }
        }
        .frame(width: 80, height: 5)
    }

    /// Mini Monitor de Atividade: quatro linhas, barras que vão do verde ao vermelho com a carga.
    private var maquina: some View {
        let u = c.uso
        return VStack(alignment: .leading, spacing: 5) {
            Text("MÁQUINA AGORA").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            medida("CPU", "cpu", fracao: u.cpu, u.cpu.map { "\(Int(($0 * 100).rounded()))%" } ?? "…")
            medida("Memória", "memorychip", fracao: u.memoriaUsada.map { $0 / u.memoriaTotal },
                   Fmt.memoria(u.memoriaUsada, de: u.memoriaTotal))
            medida("Disco", "internaldrive", fracao: u.discoLivre.flatMap { l in u.discoTotal.map { 1 - l / $0 } },
                   u.discoLivre.map { Fmt.bytes($0) + " livres" } ?? "…")
                .help("Lendo \(Fmt.taxa(u.discoLe)) · gravando \(Fmt.taxa(u.discoGrava))")
            medida("Rede", "network", "↓ \(Fmt.taxa(u.redeDesce))   ↑ \(Fmt.taxa(u.redeSobe))")
        }
    }

    /// Saúde da bateria: capacidade, ciclos, temperatura, o que pode viciar agora e dicas.
    private var saudeBateria: some View {
        let u = c.uso
        return VStack(alignment: .leading, spacing: 5) {
            Text("SAÚDE DA BATERIA").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            if let cap = u.capacidadeBateria {
                // 100% é bateria nova; perto de 80% a Apple já recomenda trocar
                medida("Capacidade", "battery.100", fracao: cap / 100,
                       cor: Color(hue: 0.33 * min(1, max(0, (cap - 70) / 30)), saturation: 0.75, brightness: 0.85),
                       "\(Int(cap.rounded(.up)))% da original") // os Ajustes do Sistema arredondam pra cima
            }
            if let ciclos = u.ciclos {
                medida("Ciclos", "arrow.triangle.2.circlepath", fracao: Double(ciclos) / Double(u.ciclosProjeto),
                       "\(ciclos) de \(u.ciclosProjeto)")
            }
            if let t = u.tempBateria {
                medida("Calor", "thermometer.medium",
                       "\(Int(t.rounded())) °C · \(t >= 42 ? "muito quente" : t >= 38 ? "quente" : "normal")\(u.carregando ? " · carregando" : "")")
            }
            ForEach(c.cuidados) { cuidado in
                Label {
                    Text(cuidado.texto).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.system(size: 11))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }
            DisclosureGroup("Como não viciar a bateria") {
                VStack(alignment: .leading, spacing: 4) {
                    dica("Calor é o pior inimigo: nada de cama, colo, sol ou carro fechado.")
                    dica("Ficar sempre em 100% na tomada cansa a bateria. Deixe o Carregamento Otimizado ligado.")
                    dica("Evite chegar perto de zero. O melhor é ficar entre 20% e 80%.")
                    dica("Não precisa descarregar até o fim pra \"não viciar\": bateria de lítio não tem memória.")
                }
                .padding(.top, 4)
            }
            .font(.system(size: 11))
        }
    }

    private func dica(_ texto: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            Text(texto).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
    }

    /// Linha com título, barra (opcional) e valor. A barra vai do verde ao vermelho com a carga, se `cor` não vier.
    private func medida(_ titulo: String, _ icone: String, fracao: Double? = nil, cor: Color? = nil, _ valor: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icone).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(titulo).font(.system(size: 11.5)).frame(width: 72, alignment: .leading)
            if let f = fracao { barra(f, cor: cor) }
            Spacer(minLength: 4)
            Text(valor).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// Verde com a bateria cheia, passando por amarelo e laranja até o vermelho no limite em que a coruja deixa dormir.
    private func corBateria(_ b: Int) -> Color {
        let t = min(1, max(0, Double(b - c.bateriaMin) / Double(max(1, 100 - c.bateriaMin))))
        return Color(hue: 0.33 * t, saturation: 0.8, brightness: 0.85)
    }

    private func corCalor(_ t: ProcessInfo.ThermalState) -> Color {
        switch t {
        case .nominal: .teal
        case .fair: .yellow
        case .serious: .orange
        default: .red
        }
    }

    private func iconeCalor(_ t: ProcessInfo.ThermalState) -> String {
        guard #available(macOS 13.0, *) else { return "thermometer" } // os de nível só existem do 13 em diante
        return switch t {
        case .nominal: "thermometer.low"
        case .fair: "thermometer.medium"
        default: "thermometer.high"
        }
    }

    private func chip(_ texto: String, _ icone: String, cor: Color) -> some View {
        Label {
            Text(texto)
        } icon: {
            Image(systemName: icone).foregroundStyle(cor)
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(cor.opacity(0.18)))
    }

    /// Ajustes ficam recolhidos: o painel cabe em tela pequena e quase ninguém mexe neles todo dia.
    private var opcoes: some View {
        DisclosureGroup(isExpanded: $c.ajustesAbertos) {
            VStack(alignment: .leading, spacing: 7) {
                opcao("Travar a tela ao fechar acordado", "lock.fill", $c.travarAoFechar)
                opcao("Piar ao fechar acordado (hu-hu)", "speaker.wave.2.fill", $c.piar)
                opcao("Abrir junto com o Mac", "power", Binding(get: { c.abreNoLogin }, set: { c.abreNoLogin = $0 }))
                opcao("Mostrar a coruja na barra de cima", "menubar.rectangle", $c.naBarra)
                Button { c.abrirAjustesDaBarra() } label: { rotulo("Esconder ícones de outros apps…", "eye.slash") }
                    .buttonStyle(.plain)
                opcao("Avisar o que pode viciar a bateria", "bell.badge.fill", $c.avisosBateria)
                opcao("Dormir se o Mac esquentar demais", "flame.fill", $c.guardaCalor)
                HStack {
                    rotulo("Dormir se a bateria chegar a \(c.bateriaMin)%", "battery.25")
                    Spacer()
                    Stepper("", value: $c.bateriaMin, in: 5...50, step: 5).labelsHidden()
                }
            }
            .padding(.top, 6)
        } label: {
            Text("AJUSTES").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private func rotulo(_ texto: String, _ icone: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icone).foregroundStyle(.secondary).frame(width: 16)
            Text(texto)
        }
        .font(.system(size: 12))
    }

    private func opcao(_ texto: String, _ icone: String, _ valor: Binding<Bool>) -> some View {
        HStack {
            rotulo(texto, icone)
            Spacer()
            Toggle("", isOn: valor).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }

    private var diario: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("DIÁRIO DA TAMPA").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(c.diario.prefix(3)) { s in
                HStack(spacing: 6) {
                    Image(systemName: s.dormiu ? "moon.zzz.fill" : "eye.fill")
                        .foregroundStyle(.secondary).frame(width: 14)
                    Text(s.resumo).font(.system(size: 11)).lineLimit(1)
                }
            }
        }
    }

    private var rodape: some View {
        HStack(spacing: 6) {
            Button { c.dormirJa() } label: { Label("Dormir", systemImage: "moon.fill") }
                .help("Põe o Mac pra dormir agora")
            Button { c.travarJa() } label: { Label("Travar", systemImage: "lock.fill") }
                .help("Trava a tela agora (pra voltar, só com a senha)")
            if !c.discos.isEmpty {
                Button { c.ejetarTudo() } label: { Label("Ejetar", systemImage: "eject.fill") }
                    .help("Ejeta \(c.discos.map(\.lastPathComponent).joined(separator: ", ")) pra você poder tirar o cabo")
            }
            Button { c.cafezinho.toggle() } label: {
                Image(systemName: c.cafezinho ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .foregroundStyle(c.cafezinho ? Color.accentColor : Color.secondary)
            }
            .help(c.cafezinho ? "Cafezinho ligado: a tela não apaga sozinha" : "Cafezinho: não deixar a tela apagar sozinha")
            Spacer()
            Menu {
                Button("Abrir a Coruja completa") { c.abrirJanela() }
                Button("Apagar a tela") { c.apagarTela() }
                Button("Procurar atualização") { c.procurarAtualizacao(manual: true) }
                if c.autorizado { Button("Remover autorização do sistema") { c.desautorizar() } }
                Divider()
                Button(c.autorizado ? "Sair (o Mac volta a dormir ao fechar)" : "Sair") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .controlSize(.small)
    }
}

// MARK: - Desenho (ícone da barra, coruja do painel e ícone do app saem do mesmo traço)

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Desenho {
    /// Ponto no quadro 100×100 da coruja (y pra cima) dentro de r.
    private static func p(_ r: NSRect, _ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: r.minX + x * r.width / 100, y: r.minY + y * r.height / 100)
    }

    private static func circulo(_ r: NSRect, _ x: CGFloat, _ y: CGFloat, _ raio: CGFloat) -> NSBezierPath {
        let k = r.width / 100
        return NSBezierPath(ovalIn: NSRect(x: r.minX + (x - raio) * k, y: r.minY + (y - raio) * k,
                                           width: 2 * raio * k, height: 2 * raio * k))
    }

    private static func silhueta(_ r: NSRect) -> NSBezierPath {
        let b = NSBezierPath()
        b.move(to: p(r, 50, 4))
        b.curve(to: p(r, 10, 42), controlPoint1: p(r, 24, 4), controlPoint2: p(r, 10, 20))
        b.line(to: p(r, 12, 68))
        b.line(to: p(r, 19, 96))
        b.line(to: p(r, 37, 80))
        b.curve(to: p(r, 63, 80), controlPoint1: p(r, 45, 83), controlPoint2: p(r, 55, 83))
        b.line(to: p(r, 81, 96))
        b.line(to: p(r, 88, 68))
        b.line(to: p(r, 90, 42))
        b.curve(to: p(r, 50, 4), controlPoint1: p(r, 90, 20), controlPoint2: p(r, 76, 4))
        b.close()
        return b
    }

    private static func olhoFechado(_ r: NSRect, _ x: CGFloat, espessura: CGFloat) -> NSBezierPath {
        let b = NSBezierPath()
        b.move(to: p(r, x - 11, 54))
        b.curve(to: p(r, x + 11, 54), controlPoint1: p(r, x - 5, 45), controlPoint2: p(r, x + 5, 45))
        b.lineWidth = espessura * r.width / 100
        b.lineCapStyle = .round
        return b
    }

    private static func bico(_ r: NSRect) -> NSBezierPath {
        let b = NSBezierPath()
        b.move(to: p(r, 44, 41))
        b.line(to: p(r, 56, 41))
        b.line(to: p(r, 50, 29))
        b.close()
        return b
    }

    private static func fonteSBR(_ tamanho: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: tamanho, weight: .heavy)
        guard let arredondada = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: arredondada, size: tamanho) ?? base
    }

    /// "SBR" pequeno no peito da coruja, logo abaixo da cara (tamanho e base no quadro 100×100).
    private static func sbrNoPeito(_ r: NSRect, tamanho: CGFloat, base: CGFloat, cor: NSColor) {
        let k = r.width / 100
        let fonte = fonteSBR(tamanho * k)
        let sbr = NSAttributedString(string: "SBR", attributes: [.font: fonte, .foregroundColor: cor, .kern: tamanho * k * 0.04])
        sbr.draw(at: NSPoint(x: r.midX - sbr.size().width / 2, y: r.minY + base * k + fonte.descender))
    }

    /// Glifo da barra de menu, com "SBR" vazado no peito. Olho aberto = fechar a tampa não põe o Mac pra dormir.
    static func barra(acordada: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current else { return false }
            NSColor.black.set()
            silhueta(r).fill()
            ctx.compositingOperation = .destinationOut
            if acordada {
                circulo(r, 33, 53, 14).fill()
                circulo(r, 67, 53, 14).fill()
                ctx.compositingOperation = .sourceOver
                circulo(r, 33, 52, 6.5).fill()
                circulo(r, 67, 52, 6.5).fill()
                ctx.compositingOperation = .destinationOut
            } else {
                olhoFechado(r, 33, espessura: 7).stroke()
                olhoFechado(r, 67, espessura: 7).stroke()
            }
            bico(r).fill()
            sbrNoPeito(r, tamanho: 17, base: 11, cor: .black)
            ctx.compositingOperation = .sourceOver
            return true
        }
        img.isTemplate = true
        return img
    }

    /// A coruja colorida (painel e ícone do app).
    static func colorida(_ r: NSRect, olhosAbertos: Bool) {
        NSGradient(starting: NSColor(hex: 0xA77246), ending: NSColor(hex: 0x5B3820))?.draw(in: silhueta(r), angle: -90)
        sbrNoPeito(r, tamanho: 12, base: 13, cor: NSColor(hex: 0xF1D9B5))
        NSColor(hex: 0xF1D9B5).setFill() // máscara clara em volta dos olhos
        circulo(r, 33, 53, 19).fill()
        circulo(r, 67, 53, 19).fill()
        if olhosAbertos {
            NSColor(hex: 0xFFC233).setFill()
            circulo(r, 33, 53, 13).fill()
            circulo(r, 67, 53, 13).fill()
            NSColor(hex: 0x1F1308).setFill()
            circulo(r, 34, 52, 7).fill()
            circulo(r, 66, 52, 7).fill()
            NSColor.white.setFill()
            circulo(r, 31.5, 55, 2.4).fill()
            circulo(r, 63.5, 55, 2.4).fill()
        } else {
            NSColor(hex: 0x4A2E19).setStroke()
            olhoFechado(r, 33, espessura: 4.5).stroke()
            olhoFechado(r, 67, espessura: 4.5).stroke()
        }
        NSColor(hex: 0xF08A24).setFill()
        bico(r).fill()
    }

    static func cabecalho(olhosAbertos: Bool) -> NSImage {
        NSImage(size: NSSize(width: 46, height: 46), flipped: false) { r in
            colorida(r, olhosAbertos: olhosAbertos)
            return true
        }
    }

    /// Ícone do app: céu de noite, lua, galho e a coruja de olho aberto.
    static func icone(lado: Int) -> Data? {
        guard let rep = bitmap(lado) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = CGFloat(lado)
        let corpo = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
        let fundo = NSBezierPath(roundedRect: corpo, xRadius: s * 0.18, yRadius: s * 0.18)
        NSGradient(starting: NSColor(hex: 0x3A3585), ending: NSColor(hex: 0x0D0F2E))?.draw(in: fundo, angle: -90)
        fundo.addClip()
        NSColor.white.withAlphaComponent(0.85).setFill() // estrelas
        for (x, y, raio) in [(0.22, 0.80, 0.010), (0.34, 0.86, 0.006), (0.50, 0.82, 0.007), (0.16, 0.62, 0.005), (0.86, 0.50, 0.006)] {
            NSBezierPath(ovalIn: NSRect(x: s * (x - raio), y: s * (y - raio), width: s * raio * 2, height: s * raio * 2)).fill()
        }
        let lua = NSRect(x: s * 0.66, y: s * 0.70, width: s * 0.15, height: s * 0.15) // lua crescente
        NSGraphicsContext.saveGraphicsState()
        let recorte = NSBezierPath(rect: corpo)
        recorte.appendOval(in: lua.offsetBy(dx: s * 0.05, dy: s * 0.035))
        recorte.windingRule = .evenOdd
        recorte.addClip()
        NSColor(hex: 0xFFE7A3).setFill()
        NSBezierPath(ovalIn: lua).fill()
        NSGraphicsContext.restoreGraphicsState()
        let galho = NSBezierPath() // galho onde ela pousa
        galho.move(to: NSPoint(x: s * 0.08, y: s * 0.17))
        galho.curve(to: NSPoint(x: s * 0.92, y: s * 0.20),
                    controlPoint1: NSPoint(x: s * 0.35, y: s * 0.12), controlPoint2: NSPoint(x: s * 0.65, y: s * 0.24))
        galho.lineWidth = s * 0.035
        galho.lineCapStyle = .round
        NSColor(hex: 0x4A3020).setStroke()
        galho.stroke()
        colorida(NSRect(x: s * 0.21, y: s * 0.155, width: s * 0.58, height: s * 0.58), olhosAbertos: true)
        NSColor(hex: 0xF08A24).setFill() // pezinhos
        for x in [0.43, 0.53] {
            NSBezierPath(roundedRect: NSRect(x: s * x, y: s * 0.158, width: s * 0.04, height: s * 0.022),
                         xRadius: s * 0.01, yRadius: s * 0.01).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Gera o Coruja.iconset (o build.sh vira .icns) e prévias pra conferir o traço.
    static func exportar(para pasta: String) {
        let conjunto = "\(pasta)/Coruja.iconset"
        try? FileManager.default.createDirectory(atPath: conjunto, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for escala in [1, 2] {
                let nome = escala == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try? icone(lado: base * escala)?.write(to: URL(fileURLWithPath: "\(conjunto)/\(nome)"))
            }
        }
        for (nome, img) in [("barra-acordada", barra(acordada: true)), ("barra-dormindo", barra(acordada: false)),
                            ("cabecalho", cabecalho(olhosAbertos: true))] {
            guard let rep = bitmap(Int(img.size.width * 8), Int(img.size.height * 8)) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let r = NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)
            NSColor.white.setFill()
            r.fill()
            img.draw(in: r)
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(pasta)/\(nome).png"))
        }
    }

    private static func bitmap(_ largura: Int, _ altura: Int? = nil) -> NSBitmapImageRep? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: largura, pixelsHigh: altura ?? largura, bitsPerSample: 8, samplesPerPixel: 4,
                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    }
}

// MARK: - Teste e prévia (rodam pela linha de comando, não mexem no sono)

enum Teste {
    @MainActor static func rodar() -> Int32 {
        var falhas: Int32 = 0
        func confere(_ ok: Bool, _ nome: String) {
            print(ok ? "  ok      " : "  FALHOU  ", nome)
            if !ok { falhas += 1 }
        }
        let agora = Date()
        func d(_ m: Modo, tomada: Bool = false, bateria: Int? = 80, calor: ProcessInfo.ThermalState = .nominal,
               prazo: Date? = nil, vivo: Bool = true) -> (acordado: Bool, trava: String?) {
            Coruja.decidir(modo: m, naTomada: tomada, bateria: bateria, bateriaMin: 15, calor: calor,
                           guardaCalor: true, agora: agora, prazo: prazo, alvoVivo: vivo)
        }

        print("Decisão")
        confere(!d(.dormir, tomada: true).acordado, "dormir nunca segura o Mac")
        confere(d(.acordado).acordado, "acordado na bateria com 80%")
        confere(!d(.acordado, bateria: 15).acordado && d(.acordado, bateria: 15).trava != nil,
                "bateria no limite derruba o modo acordado")
        confere(d(.acordado, tomada: true, bateria: 5).acordado, "na tomada, bateria baixa não importa")
        confere(d(.acordado, bateria: nil).acordado, "Mac sem bateria não trava")
        confere(!d(.tomada).acordado, "só na tomada: na bateria dorme")
        confere(d(.tomada, tomada: true).acordado, "só na tomada: no carregador segura")
        confere(!d(.acordado, calor: .serious).acordado, "calor sério derruba")
        confere(d(.acordado, calor: .fair).acordado, "morno tá de boa")
        confere(d(.tempo, prazo: agora + 60).acordado, "tempo no prazo segura")
        confere(!d(.tempo, prazo: agora - 1).acordado, "tempo vencido solta")
        confere(!d(.tempo).acordado, "tempo sem prazo solta")
        confere(!d(.processo, vivo: false).acordado, "processo terminou, solta")

        print("Processos")
        confere(Proc.nomeAmigavel("/x/.venv/bin/python3.12 /x/.venv/bin/dbt run --select y") == "dbt run",
                "python + dbt vira “dbt run”")
        confere(Proc.nomeAmigavel("/opt/homebrew/bin/ffmpeg -i a.mov b.mp4") == "ffmpeg", "binário direto vira o nome dele")
        confere(Proc.vivo(getpid()) && !Proc.vivo(99_999_999), "sabe se um pid está vivo")

        print("Ícones")
        let simbolos = Modo.allCases.map(\.icone) + [
            "battery.100", "battery.75", "battery.50", "battery.25", "battery.0", "powerplug.fill", "thermometer",
            "thermometer.low", "thermometer.medium", "thermometer.high", "display", "cup.and.saucer.fill",
            "lock.fill", "speaker.wave.2.fill", "flame.fill", "key.fill", "checkmark.circle.fill", "moon.fill", "ellipsis.circle",
            "cpu", "memorychip", "internaldrive", "network", "cup.and.saucer", "bell.badge.fill", "battery.100",
            "arrow.triangle.2.circlepath", "exclamationmark.triangle.fill", "leaf.fill", "eject.fill", "power",
            "envelope.fill", "calendar", "chart.line.uptrend.xyaxis", "laptopcomputer", "sparkles", "qrcode",
            "checkmark.seal.fill", "arrow.up.left.and.arrow.down.right", "checkmark",
        ]
        let faltando = simbolos.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        confere(faltando.isEmpty, "todos os ícones existem neste macOS" + (faltando.isEmpty ? "" : ", faltam: \(faltando)"))

        print("Cuidados com a bateria")
        func cs(_ nivel: Int? = 50, tomada: Bool = false, carregando: Bool = false, temp: Double? = 30, cap: Double? = 97,
                ciclos: Int? = 100, cheiaHa: TimeInterval = 0, amperagem: Int? = nil) -> [String] {
            Coruja.cuidados(nivel: nivel, naTomada: tomada, carregando: carregando, temp: temp, capacidade: cap,
                            ciclos: ciclos, ciclosProjeto: 1000, cheiaHa: cheiaHa, amperagem: amperagem, carregadorW: 30).map(\.id)
        }
        confere(cs(80, tomada: true, amperagem: -900) == ["carregador-fraco"], "na tomada e descendo: carregador fraco avisa")
        confere(cs(80, tomada: true, carregando: true, amperagem: 2000).isEmpty, "carregando normal não avisa")
        confere(cs(80, tomada: true, amperagem: -20).isEmpty, "segurando em 80% (carregamento otimizado) não avisa")
        confere(cs().isEmpty, "bateria de boa: nenhum alerta")
        confere(cs(tomada: true, carregando: true, temp: 39) == ["quente-carregando"], "quente carregando avisa")
        confere(cs(tomada: true, carregando: true, temp: 36).isEmpty, "morna carregando não incomoda")
        confere(cs(temp: 43) == ["quente"], "muito quente avisa")
        confere(cs(100, tomada: true, cheiaHa: 7 * 3600) == ["cheia"], "horas em 100% na tomada avisa")
        confere(cs(100, tomada: true, cheiaHa: 3600).isEmpty, "pouco tempo em 100% não avisa")
        confere(cs(8) == ["quase-zero"], "quase zero avisa")
        confere(cs(8, tomada: true).isEmpty, "quase zero já na tomada não avisa")
        confere(cs(cap: 78) == ["gasta"], "capacidade abaixo de 80% avisa")
        confere(cs(ciclos: 950) == ["ciclos"], "ciclos perto do limite avisa")

        print("Modo Pouca Energia e quem gasta")
        let custom = "Battery Power:\n lowpowermode         1\n sleep 1\nAC Power:\n lowpowermode         0\n"
        confere(PoucaEnergia.doSistema(custom) == .naBateria, "lê “na bateria” do pmset")
        confere(PoucaEnergia.doSistema(custom.replacingOccurrences(of: "lowpowermode         0", with: "lowpowermode         1"))
            == .sempre, "lê “sempre”")
        confere(PoucaEnergia.doSistema("Battery Power:\n lowpowermode 0\nAC Power:\n lowpowermode 0\n") == .nunca, "lê “nunca”")
        confere(Gastos.nomeDoApp("/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)")
            == "Google Chrome", "ajudante do Chrome conta como Chrome")
        confere(Gastos.nomeDoApp("/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer") == "Tela e janelas",
                "nome amigável pro WindowServer")
        confere(Gastos.nomeDoApp("/usr/bin/top") == nil, "o próprio top fica de fora")
        confere(Gastos.nomeDoApp("/System/Library/DriverExtensions/com.apple.DriverKit-AppleBCMWLAN.dext/com.apple.DriverKit-AppleBCMWLAN")
            == "Wi-Fi", "driver de Wi-Fi vira “Wi-Fi”")

        print("Atualização")
        let k = Curve25519.Signing.PrivateKey()
        let pacote = Data("coruja".utf8)
        let assinatura = (try? k.signature(for: pacote))?.base64EncodedString() ?? ""
        let publica = k.publicKey.rawRepresentation.base64EncodedString()
        confere(Atualizacao.assinaturaValida(pacote, assinatura, chave: publica), "assinatura certa passa")
        confere(!Atualizacao.assinaturaValida(Data("corujo".utf8), assinatura, chave: publica), "arquivo adulterado é recusado")
        confere(!Atualizacao.assinaturaValida(pacote, assinatura), "assinatura de outra chave é recusada")
        confere(Data(base64Encoded: Atualizacao.chavePublica)
            .flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) } != nil, "chave pública embutida é válida")
        print("  endereço: \(Atualizacao.endereco?.absoluteString ?? "nenhum")   build atual: \(Atualizacao.buildAtual)")

        print("Pro")
        let kl = Curve25519.Signing.PrivateKey()
        let pubL = kl.publicKey.rawRepresentation.base64EncodedString()
        let tk = Licenca.emitir(email: "teste@sbrlogic", dias: 30, com: kl) ?? ""
        confere(Licenca.ler(tk, chave: pubL)?.valida == true, "licença assinada destrava o Pro")
        confere(Licenca.ler(tk.replacingOccurrences(of: ".", with: "x."), chave: pubL) == nil, "licença adulterada é recusada")
        confere(Licenca.ler(tk) == nil, "licença de outra chave é recusada")
        confere(Licenca.ler(Licenca.emitir(email: "x", dias: -1, com: kl) ?? "", chave: pubL)?.valida == false, "licença vencida não destrava")
        confere(Data(base64Encoded: Licenca.chavePublica).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) } != nil,
                "chave pública das licenças é válida")
        var lt = Leitura()
        lt.bateria = 64
        var ut = Uso()
        ut.capacidadeBateria = 96.5
        ut.tempBateria = 33
        let ln = Historico.linha(lt, ut, em: Date(timeIntervalSince1970: 1_800_000_000)) ?? ""
        let pt = Historico.ponto(Substring(ln.trimmingCharacters(in: .newlines)))
        confere(pt?.carga == 64 && pt?.saude == 96.5 && pt?.temp == 33 && pt?.tomada == true, "histórico grava e lê a mesma coisa")
        print("  vim do windows agora: " + VimDoWindows.lista.map { "\($0.id)=\(VimDoWindows.ler($0.id) ? "sim" : "não")" }.joined(separator: " "))

        print("Som")
        let wav = Som.wav()
        confere(NSSound(data: wav) != nil, "piado vira um WAV que o macOS toca (\(wav.count / 1024) KB)")
        if let i = CommandLine.arguments.firstIndex(of: "--teste"), i + 1 < CommandLine.arguments.count {
            try? wav.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        }

        print("Este Mac agora")
        let l = Sensor.ler()
        let pmset = Shell.rodar("/usr/bin/pmset", ["-g"]).saida
            .range(of: #"SleepDisabled\s+1"#, options: .regularExpression) != nil
        print("  tampa: \(l.tampaExiste ? (l.tampaFechada ? "fechada" : "aberta") : "não tem")")
        print("  sono desligado (SleepDisabled): \(l.sonoDesligado)   pmset -g diz: \(pmset)")
        print("  energia: \(l.naTomada ? "tomada" : "bateria") \(l.bateria.map { "\($0)%" } ?? "")   calor: \(Coruja.textoCalor(l.calor))   monitor externo: \(l.monitorExterno)")
        print("  trava de tela disponível: \(Tela.travaDisponivel)   autorização instalada: \(Permissao.instalada)   abre junto com o Mac: \(Login.ligado)")
        confere(l.sonoDesligado == pmset, "IORegistry bate com o pmset -g")
        _ = Monitor.ler()
        Thread.sleep(forTimeInterval: 1)
        let u = Monitor.ler()
        print("  CPU: \(u.cpu.map { "\(Int(($0 * 100).rounded()))%" } ?? "?")   memória: \(Fmt.memoria(u.memoriaUsada, de: u.memoriaTotal))   disco: \(u.discoLivre.map { Fmt.bytes($0) } ?? "?") livres")
        print("  rede: ↓ \(Fmt.taxa(u.redeDesce)) ↑ \(Fmt.taxa(u.redeSobe))   disco: lendo \(Fmt.taxa(u.discoLe)), gravando \(Fmt.taxa(u.discoGrava))   temperatura: \(u.temperatura.map { "\(Int($0.rounded()))°C" } ?? "indisponível")")
        confere(u.cpu != nil && u.memoriaUsada != nil && u.discoLivre != nil, "mini monitor lê CPU, memória e disco")
        print("  bateria: capacidade \(u.capacidadeBateria.map { "\(Int($0.rounded(.up)))%" } ?? "?") · \(u.ciclos.map(String.init) ?? "?") de \(u.ciclosProjeto) ciclos · \(u.tempBateria.map { "\(Int($0.rounded())) °C" } ?? "temperatura ?") · carregando: \(u.carregando ? "sim" : "não")")
        if l.bateria != nil { confere(u.capacidadeBateria != nil && u.ciclos != nil, "lê a saúde da bateria") }
        let tempo = l.minutosRestantes.map { "dura ~\(Fmt.duracao(Double($0) * 60))" }
            ?? l.minutosParaEncher.map { "enche em \(Fmt.duracao(Double($0) * 60))" } ?? "sem estimativa"
        let lpm = PoucaEnergia.doSistema(Shell.rodar("/usr/bin/pmset", ["-g", "custom"]).saida).titulo
        print("  tempo: \(tempo)   carregador: \(l.carregadorW.map { "\($0) W" } ?? "-")   pouca energia: \(l.poucaEnergia ? "ligado" : "desligado") (configurado: \(lpm))   amperagem: \(u.amperagem.map { "\($0) mA" } ?? "?")")
        let g = Gastos.ler()
        print("  gastando mais agora: \(g.map { "\($0.nome) \(Int($0.energia.rounded()))" }.joined(separator: ", "))")
        confere(!g.isEmpty, "mede quem está gastando energia")
        print(falhas == 0 ? "Tudo certo." : "\(falhas) falha(s).")
        return falhas
    }
}

extension Notification.Name {
    /// O botão "Ver como a coruja avisa" pede pro item da barra mostrar o aviso de compromisso.
    static let corujaTestarAviso = Notification.Name("coruja.testarAviso")
}

extension NSImage {
    /// A mesma imagem girada em volta do centro (em graus), do mesmo tamanho. Continua modelo (template) se era.
    func girada(_ graus: CGFloat) -> NSImage {
        let nova = NSImage(size: size, flipped: false) { r in
            let t = NSAffineTransform()
            t.translateX(by: r.midX, yBy: r.midY)
            t.rotate(byDegrees: graus)
            t.translateX(by: -r.midX, yBy: -r.midY)
            t.concat()
            self.draw(in: r)
            return true
        }
        nova.isTemplate = isTemplate
        return nova
    }
}

enum Previa {
    /// Renderiza o painel em PNG (claro e escuro) sem precisar abrir o app.
    @MainActor static func salvar(em pasta: String) {
        _ = NSApplication.shared
        _ = Coruja.shared
        Thread.sleep(forTimeInterval: 1.5) // CPU e rede precisam de duas medidas pra virar número
        Coruja.shared.tick()
        Coruja.shared.historico = Historico.ler(dias: 7)
        Coruja.shared.lerAjustesWindows()
        Coruja.shared.ajustesAbertos = true // a prévia mostra os ajustes abertos
        Mural.shared.atualizar() // notícias e tempo de verdade (com Pro e internet)
        RunLoop.main.run(until: Date().addingTimeInterval(6))
        print("letreiro: " + Mural.shared.textosLetreiro().joined(separator: " | "))
        // Quadros da coruja avisando de compromisso: balança de cabeça pra baixo e pisca
        let quadros = NSImage(size: NSSize(width: 4 * 80, height: 72), flipped: false) { _ in
            for (i, (aberta, angulo)) in [(true, 166.0), (true, 180.0), (false, 194.0), (true, 180.0)].enumerated() {
                Desenho.barra(acordada: aberta).girada(CGFloat(angulo)).draw(in: NSRect(x: CGFloat(i) * 80 + 4, y: 4, width: 64, height: 64))
            }
            return true
        }
        if let tiff = quadros.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(pasta)/coruja-alerta.png"))
        }
        for (nome, aparencia) in [("claro", NSAppearance.Name.aqua), ("escuro", NSAppearance.Name.darkAqua)] {
            foto(Painel(c: Coruja.shared), aparencia, "\(pasta)/painel-\(nome).png")
            foto(TelaCheia(c: Coruja.shared).frame(width: 1120, height: 780), aparencia, "\(pasta)/janela-\(nome).png")
            foto(Planos(c: Coruja.shared), aparencia, "\(pasta)/planos-\(nome).png")
            foto(EscolherCartoes(m: Mural.shared, c: Coruja.shared), aparencia, "\(pasta)/cartoes-\(nome).png")
            foto(VStack(spacing: 16) {
                Cartao(c: Coruja.shared, id: .saude) { CartaoSaude(m: Mural.shared) }
                Cartao(c: Coruja.shared, id: .fones) { CartaoFones(m: Mural.shared) }
            }
            .padding(20).frame(width: 420).background(FundoNoite()), aparencia, "\(pasta)/novos-\(nome).png")
            // Cartão esperando aprovação, pra conferir o desenho sem servidor
            Coruja.shared.pix = CobrancaPix(txid: "previa", valor: Servidor.preco, link: URL(string: "https://pagamento.efipay.com.br"))
            Coruja.shared.pixStatus = "Esperando a aprovação do cartão…"
            foto(Planos(c: Coruja.shared), aparencia, "\(pasta)/planos-cartao-\(nome).png")
            Coruja.shared.pararPix()
        }
    }

    @MainActor private static func foto<V: View>(_ conteudo: V, _ aparencia: NSAppearance.Name, _ arquivo: String) {
        let v = NSHostingView(rootView: conteudo.background(Color(nsColor: .windowBackgroundColor)))
        v.appearance = NSAppearance(named: aparencia)
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let janela = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
        janela.contentView = v
        v.layoutSubtreeIfNeeded()
        v.display()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arquivo))
    }
}
