// Janela grande da Coruja SBRLogic: o painel de sempre + os recursos do Pro
// (E-mails, Agenda, Histórico da bateria e ajustes "Vim do Windows").

import AppKit
import CoreLocation
import CryptoKit
import SwiftUI

// MARK: - A janela

@MainActor
final class Janela: NSObject, NSWindowDelegate {
    static let shared = Janela()
    private var janela: NSWindow?

    func abrir() {
        if janela == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 780),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Coruja SBRLogic"
            w.contentViewController = NSHostingController(rootView: TelaCheia(c: Coruja.shared))
            w.collectionBehavior.insert(.fullScreenPrimary)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("Coruja janela")
            janela = w
        }
        Coruja.shared.lerAjustesWindows()
        Coruja.shared.historico = Historico.ler(dias: 7)
        Mural.shared.atualizar()
        let ativaComoBarra = NSApp.isActive && NSApp.activationPolicy() != .regular
        NSApp.setActivationPolicy(.regular) // com a janela aberta, a coruja aparece no Dock e no ⌘Tab
        janela?.makeKeyAndOrderFront(nil)
        guard ativaComoBarra else { return NSApp.activate(ignoringOtherApps: true) }
        // Veio do ⤢ do painel: a coruja já estava ativa como app de barra, e aí o macOS deixa o menu lá de cima
        // com o app de antes (Claude, Chrome...). Passar o foco pelo Dock e voltar faz o menu vir pra coruja.
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            principal {
                NSApp.activate(ignoringOtherApps: true)
                Janela.shared.janela?.makeKeyAndOrderFront(nil)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        // fechou a janela: volta a ser só a coruja na barra. Sem a coruja na barra, fica no Dock pra dar pra voltar.
        if Coruja.shared.naBarra { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: - Conteúdo

struct TelaCheia: View {
    @ObservedObject var c: Coruja

    var body: some View {
        VStack(spacing: 0) {
            topo
            Divider()
            HStack(alignment: .top, spacing: 16) {
                ScrollView { Painel(c: c, naJanela: true) }
                    .frame(width: 360)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.03)))
                VStack(spacing: 16) {
                    Cartao(c: c, id: "tempo", titulo: "Tempo", icone: "cloud.sun.fill", cresce: false) { CartaoTempo(m: Mural.shared) }
                    Cartao(c: c, id: "noticias", titulo: "Notícias", icone: "newspaper.fill") { CartaoNoticias(m: Mural.shared) }
                    Cartao(c: c, id: "emails", titulo: "E-mails principais", icone: "envelope.fill") {
                        EmBreve(texto: "Conecte o seu Outlook e veja aqui só os e-mails não lidos que importam, com atalho pra abrir.")
                    }
                    Cartao(c: c, id: "agenda", titulo: "Agenda do dia", icone: "calendar") {
                        EmBreve(texto: "Seus compromissos de hoje e o próximo, puxados do Outlook.")
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                VStack(spacing: 16) {
                    Cartao(c: c, id: "historico", titulo: "Histórico da bateria", icone: "chart.line.uptrend.xyaxis") {
                        GraficoBateria(pontos: c.historico)
                    }
                    Cartao(c: c, id: "windows", titulo: "Vim do Windows", icone: "laptopcomputer") { AjustesWindows(c: c) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(16)
        }
        .frame(minWidth: 1060, minHeight: 740)
        .sheet(isPresented: $c.planosAbertos) { Planos(c: c) }
        .onChange(of: c.pro) { if $0 { Mural.shared.atualizar() } } // acabou de virar Pro: já busca notícias e tempo
    }

    private var topo: some View {
        HStack(spacing: 12) {
            Image(nsImage: Desenho.cabecalho(olhosAbertos: c.acordada)).resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Coruja SBRLogic").font(.system(size: 17, weight: .bold))
                Text(situacaoPlano).font(.system(size: 12)).foregroundStyle(venceLogo ? Color.orange : Color.secondary)
            }
            Spacer()
            Button(venceLogo ? "Renovar o Pro" : c.pro ? "Meu plano" : "Conhecer o Pro") { c.planosAbertos = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var diasRestantes: Int? { c.licenca.map { Int(ceil($0.ate.timeIntervalSinceNow / 86_400)) } }
    private var venceLogo: Bool { c.pro && (diasRestantes ?? 99) <= 5 }

    private var situacaoPlano: String {
        guard let l = c.licenca else { return "Plano grátis" }
        guard l.valida else { return "Seu Pro venceu em \(Fmt.data(l.ate))" }
        return "Pro ativo até \(Fmt.data(l.ate))" + (venceLogo ? " · vence em \(diasRestantes ?? 0) dia(s)" : "")
    }
}

/// Cartão de um recurso do Pro. Sem Pro, o conteúdo fica embaçado com um cadeado por cima.
/// Um clique no título minimiza: sobra só a faixa do título e os outros cartões da coluna ganham o espaço.
struct Cartao<Conteudo: View>: View {
    @ObservedObject var c: Coruja
    @ObservedObject var m = Mural.shared
    let id: String
    let titulo: String
    let icone: String
    var cresce = true // false: fica do tamanho do conteúdo (o do tempo) e deixa o espaço pros outros
    @ViewBuilder let conteudo: () -> Conteudo

    private var aberto: Bool { !m.minimizados.contains(id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icone).foregroundStyle(Color.accentColor)
                Text(titulo).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("PRO").font(.system(size: 9.5, weight: .heavy)).tracking(0.6)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                Image(systemName: aberto ? "minus.circle" : "plus.circle").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture { m.alternar(id) }
            .help(aberto ? "Minimizar" : "Abrir")
            if aberto { corpo }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: aberto && cresce ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }

    private var corpo: some View {
        ZStack {
            conteudo()
                .disabled(!c.pro)
                .blur(radius: c.pro ? 0 : 7)
                .opacity(c.pro ? 1 : 0.35)
            if !c.pro {
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 20)).foregroundStyle(.secondary)
                    Text("Faz parte do Pro").font(.system(size: 12, weight: .semibold))
                    Button("Conhecer o Pro") { c.planosAbertos = true }.controlSize(.small)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: cresce ? .infinity : nil)
    }
}

/// Lugar guardado pra um recurso que ainda vai chegar (sem dado de mentira: só o esqueleto).
struct EmBreve: View {
    let texto: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 8) {
                    Circle().fill(Color.primary.opacity(0.12)).frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.14)).frame(width: CGFloat(150 - i * 16), height: 8)
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08)).frame(width: CGFloat(210 - i * 12), height: 7)
                    }
                }
            }
            Spacer(minLength: 6)
            Label("Chega na próxima versão", systemImage: "sparkles").font(.system(size: 11.5, weight: .semibold))
            Text(texto).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Histórico da bateria

/// Uma anotação a cada 15 minutos: carga, saúde, temperatura e tomada.
/// Fica em ~/Library/Application Support/Coruja SBRLogic/historico.csv e nunca sai do Mac.
enum Historico {
    struct Ponto {
        let data: Date
        let carga: Int
        let saude: Double?
        let temp: Double?
        let tomada: Bool
    }

    private static var arquivo: URL {
        let pasta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Coruja SBRLogic")
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta.appendingPathComponent("historico.csv")
    }

    static func linha(_ l: Leitura, _ u: Uso, em data: Date = Date()) -> String? {
        guard let carga = l.bateria else { return nil } // Mac sem bateria
        let saude = u.capacidadeBateria.map { String(format: "%.1f", $0) } ?? ""
        let temp = u.tempBateria.map { String(format: "%.1f", $0) } ?? ""
        return "\(Int(data.timeIntervalSince1970)),\(carga),\(saude),\(temp),\(l.naTomada ? 1 : 0)\n"
    }

    static func anotar(_ l: Leitura, _ u: Uso) {
        guard let linha = linha(l, u) else { return }
        let dados = Data(linha.utf8)
        if let h = try? FileHandle(forWritingTo: arquivo) {
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: dados)
            try? h.close()
        } else {
            try? dados.write(to: arquivo)
        }
    }

    static func ponto(_ linha: Substring) -> Ponto? {
        let c = linha.split(separator: ",", omittingEmptySubsequences: false)
        guard c.count == 5, let t = Double(c[0]), let carga = Int(c[1]) else { return nil }
        return Ponto(data: Date(timeIntervalSince1970: t), carga: carga, saude: Double(c[2]), temp: Double(c[3]), tomada: c[4] == "1")
    }

    static func ler(dias: Int) -> [Ponto] {
        guard let texto = try? String(contentsOf: arquivo, encoding: .utf8) else { return [] }
        let desde = Date().addingTimeInterval(-Double(dias) * 86_400)
        return texto.split(separator: "\n").compactMap(ponto).filter { $0.data >= desde }
    }
}

struct GraficoBateria: View {
    let pontos: [Historico.Ponto]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if pontos.count < 2 {
                Text("Juntando dados: a coruja anota a bateria a cada 15 minutos. Em algumas horas o gráfico aparece aqui.")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                GeometryReader { g in
                    let inicio = pontos[0].data.timeIntervalSince1970
                    let fim = max(inicio + 1, pontos[pontos.count - 1].data.timeIntervalSince1970)
                    let x = { (p: Historico.Ponto) in CGFloat((p.data.timeIntervalSince1970 - inicio) / (fim - inicio)) * g.size.width }
                    ZStack {
                        ForEach([0.0, 0.5, 1.0], id: \.self) { f in // grade em 0, 50 e 100%
                            Path {
                                $0.move(to: CGPoint(x: 0, y: g.size.height * (1 - f)))
                                $0.addLine(to: CGPoint(x: g.size.width, y: g.size.height * (1 - f)))
                            }
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                        Path { p in // carga
                            for (i, pt) in pontos.enumerated() {
                                let ponto = CGPoint(x: x(pt), y: g.size.height * (1 - CGFloat(pt.carga) / 100))
                                if i == 0 { p.move(to: ponto) } else { p.addLine(to: ponto) }
                            }
                        }
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        Path { p in // temperatura, de 20 a 50 °C
                            var comecou = false
                            for pt in pontos {
                                guard let t = pt.temp else { continue }
                                let ponto = CGPoint(x: x(pt), y: g.size.height * (1 - CGFloat(min(1, max(0, (t - 20) / 30)))))
                                if comecou { p.addLine(to: ponto) } else { p.move(to: ponto); comecou = true }
                            }
                        }
                        .stroke(Color.orange.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                }
                HStack(spacing: 14) {
                    legenda(.green, "Carga (%)")
                    legenda(.orange, "Temperatura")
                    Spacer()
                    Text("últimos 7 dias").foregroundStyle(.secondary)
                }
                .font(.system(size: 10.5))
                if let s = pontos.compactMap(\.saude).last {
                    Text("Saúde hoje: \(Int(s.rounded(.up)))% do que ela guardava nova.").font(.system(size: 11.5))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func legenda(_ cor: Color, _ texto: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(cor).frame(width: 14, height: 3)
            Text(texto)
        }
    }
}

// MARK: - Vim do Windows

/// Os ajustes que mais confundem quem vem do Windows. Cada um é um `defaults` do macOS.
struct AjusteWindows: Identifiable {
    let id: String
    let titulo: String
    let detalhe: String
    let precisaSair: Bool // só vale depois de sair e entrar de novo na conta
}

enum VimDoWindows {
    static let lista = [
        AjusteWindows(id: "rolagem", titulo: "Rolar igual ao Windows",
                      detalhe: "Desliga a \"rolagem natural\": dedos pra baixo, página pra baixo.", precisaSair: true),
        AjusteWindows(id: "toque", titulo: "Tocar pra clicar",
                      detalhe: "Um toque leve no trackpad já clica, sem precisar afundar.", precisaSair: true),
        AjusteWindows(id: "fn", titulo: "F1 a F12 como teclas normais",
                      detalhe: "Sem segurar fn. Bom pra Excel e atalhos de programa.", precisaSair: true),
        AjusteWindows(id: "extensoes", titulo: "Mostrar a extensão dos arquivos",
                      detalhe: "Aparece o .pdf, .docx e .xlsx no nome, igual ao Windows.", precisaSair: false),
        AjusteWindows(id: "prints", titulo: "Prints numa pasta Capturas",
                      detalhe: "Em vez de lotar a Mesa, os prints vão pra Mesa > Capturas.", precisaSair: false),
    ]

    private static var pastaPrints: String { NSHomeDirectory() + "/Desktop/Capturas" }

    @discardableResult
    private static func defaults(_ args: [String]) -> String {
        Shell.rodar("/usr/bin/defaults", args).saida.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func ler(_ id: String) -> Bool {
        switch id {
        case "rolagem": defaults(["read", "-g", "com.apple.swipescrolldirection"]) == "0"
        case "toque": defaults(["read", "com.apple.AppleMultitouchTrackpad", "Clicking"]) == "1"
        case "fn": defaults(["read", "-g", "com.apple.keyboard.fnState"]) == "1"
        case "extensoes": defaults(["read", "-g", "AppleShowAllExtensions"]) == "1"
        case "prints": defaults(["read", "com.apple.screencapture", "location"]) == pastaPrints
        default: false
        }
    }

    static func gravar(_ id: String, _ ligar: Bool) {
        let b = ligar ? "true" : "false"
        switch id {
        case "rolagem": defaults(["write", "-g", "com.apple.swipescrolldirection", "-bool", ligar ? "false" : "true"])
        case "toque":
            defaults(["write", "com.apple.AppleMultitouchTrackpad", "Clicking", "-bool", b])
            defaults(["write", "com.apple.driver.AppleBluetoothMultitouch.trackpad", "Clicking", "-bool", b])
            defaults(["-currentHost", "write", "-g", "com.apple.mouse.tapBehavior", "-int", ligar ? "1" : "0"])
        case "fn": defaults(["write", "-g", "com.apple.keyboard.fnState", "-bool", b])
        case "extensoes":
            defaults(["write", "-g", "AppleShowAllExtensions", "-bool", b])
            Shell.rodar("/usr/bin/killall", ["Finder"]) // o Finder reabre já mostrando
        case "prints":
            if ligar {
                try? FileManager.default.createDirectory(atPath: pastaPrints, withIntermediateDirectories: true)
                defaults(["write", "com.apple.screencapture", "location", pastaPrints])
            } else {
                defaults(["delete", "com.apple.screencapture", "location"])
            }
            Shell.rodar("/usr/bin/killall", ["SystemUIServer"])
        default: break
        }
    }
}

struct AjustesWindows: View {
    @ObservedObject var c: Coruja

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(VimDoWindows.lista) { a in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.titulo).font(.system(size: 12.5, weight: .medium))
                        Text(a.detalhe).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { c.windows[a.id] ?? false }, set: { c.mudarAjusteWindows(a, $0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            if let aviso = c.avisoWindows {
                Text(aviso).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Mural: cartões que minimizam, notícias e tempo

/// Estado dos cartões da janela grande. As escolhas (minimizados, tema, lugar e cidade) ficam guardadas.
@MainActor
final class Mural: ObservableObject {
    static let shared = Mural()
    private let ud = UserDefaults.standard
    private let geocoder = CLGeocoder()
    private var noticiasEm = Date.distantPast
    private var tempoEm = Date.distantPast

    @Published private(set) var minimizados: Set<String>
    @Published var tema: String { didSet { ud.set(tema, forKey: "noticiasTema"); buscarNoticias() } }
    @Published var lugar: String
    @Published private(set) var noticias: [Noticia] = []
    @Published private(set) var avisoNoticias: String?
    @Published private(set) var tempo: Previsao.Agora?
    @Published private(set) var avisoTempo: String?
    @Published var cidadeDigitada = ""
    @Published var trocandoCidade = false
    var temCidade: Bool { ud.string(forKey: "tempoCidade") != nil }

    private init() {
        minimizados = Set(ud.stringArray(forKey: "minimizados") ?? ["emails", "agenda"]) // os que ainda não chegaram
        tema = ud.string(forKey: "noticiasTema") ?? Noticias.temas[0].nome
        lugar = ud.string(forKey: "noticiasLugar") ?? ""
    }

    func alternar(_ id: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if minimizados.remove(id) == nil { minimizados.insert(id) }
        }
        ud.set(minimizados.sorted(), forKey: "minimizados")
    }

    /// Ao abrir a janela: busca de novo o que tiver mais de 30 minutos. Sem Pro não busca (o cartão fica trancado).
    func atualizar() {
        guard Coruja.shared.pro else { return }
        if Date().timeIntervalSince(noticiasEm) > 1800 { buscarNoticias() }
        if Date().timeIntervalSince(tempoEm) > 1800 { buscarTempo() }
    }

    func mudouLugar() {
        lugar = lugar.trimmingCharacters(in: .whitespaces)
        ud.set(lugar, forKey: "noticiasLugar")
        buscarNoticias()
    }

    func buscarNoticias() {
        guard let url = Noticias.url(tema: tema, lugar: lugar) else { return }
        noticiasEm = Date()
        if noticias.isEmpty { avisoNoticias = "Carregando as manchetes…" }
        URLSession.shared.dataTask(with: url) { dados, resposta, _ in
            let ok = (resposta as? HTTPURLResponse)?.statusCode == 200
            let itens = ok ? Noticias.ler(dados ?? Data()) : []
            DispatchQueue.main.async {
                principal {
                    let m = Mural.shared
                    guard url == Noticias.url(tema: m.tema, lugar: m.lugar) else { return } // trocou o tema no meio: vale a busca nova
                    guard ok else {
                        m.avisoNoticias = "Sem conexão agora. Tento de novo quando você abrir a janela."
                        m.noticiasEm = .distantPast
                        return
                    }
                    m.noticias = itens
                    m.avisoNoticias = itens.isEmpty ? "Nenhuma notícia encontrada pra essa busca." : nil
                }
            }
        }.resume()
    }

    func escolherCidade() {
        let texto = cidadeDigitada.trimmingCharacters(in: .whitespaces)
        guard !texto.isEmpty else { return }
        avisoTempo = "Procurando \(texto)…"
        geocoder.geocodeAddressString(texto) { lugares, _ in // a busca de endereço do próprio macOS, sem chave
            DispatchQueue.main.async { principal { Mural.shared.achou(lugares?.first, digitado: texto) } }
        }
    }

    private func achou(_ p: CLPlacemark?, digitado: String) {
        guard let p, let pos = p.location?.coordinate else {
            avisoTempo = "Não achei essa cidade. Tente com o estado, ex.: Campinas, SP."
            return
        }
        ud.set([p.locality ?? p.name ?? digitado, p.administrativeArea].compactMap { $0 }.joined(separator: ", "), forKey: "tempoCidade")
        ud.set(pos.latitude, forKey: "tempoLat")
        ud.set(pos.longitude, forKey: "tempoLon")
        trocandoCidade = false
        avisoTempo = nil
        tempo = nil
        buscarTempo()
    }

    func buscarTempo() {
        guard let cidade = ud.string(forKey: "tempoCidade") else { return }
        tempoEm = Date()
        Previsao.buscar(lat: ud.double(forKey: "tempoLat"), lon: ud.double(forKey: "tempoLon"), cidade: cidade) { agora in
            DispatchQueue.main.async {
                principal {
                    let m = Mural.shared
                    if let agora {
                        m.tempo = agora
                        m.avisoTempo = nil
                    } else {
                        m.avisoTempo = "Não consegui ver a previsão agora. Tento de novo quando você abrir a janela."
                        m.tempoEm = .distantPast
                    }
                }
            }
        }
    }
}

struct Noticia: Identifiable {
    let titulo: String
    let fonte: String
    let link: URL
    let data: Date?
    var id: String { link.absoluteString }
}

/// Manchetes do Google Notícias (RSS público, sem chave). Com cidade, vira busca pela cidade (e pelo tema) dos últimos 7 dias.
enum Noticias {
    struct Tema {
        let nome: String
        let codigo: String? // tema do Google Notícias
        let palavra: String? // entra na busca quando tem cidade
    }

    static let temas = [
        Tema(nome: "Principais", codigo: nil, palavra: nil),
        Tema(nome: "Brasil", codigo: "NATION", palavra: nil),
        Tema(nome: "Mundo", codigo: "WORLD", palavra: nil),
        Tema(nome: "Economia", codigo: "BUSINESS", palavra: "economia"),
        Tema(nome: "Tecnologia", codigo: "TECHNOLOGY", palavra: "tecnologia"),
        Tema(nome: "Esportes", codigo: "SPORTS", palavra: "esporte"),
        Tema(nome: "Entretenimento", codigo: "ENTERTAINMENT", palavra: "cultura"),
        Tema(nome: "Ciência", codigo: "SCIENCE", palavra: "ciência"),
        Tema(nome: "Saúde", codigo: "HEALTH", palavra: "saúde"),
    ]

    static func url(tema: String, lugar: String) -> URL? {
        let t = temas.first { $0.nome == tema } ?? temas[0]
        var c = URLComponents(string: "https://news.google.com/rss")
        var busca: [URLQueryItem] = []
        if !lugar.isEmpty {
            c?.path = "/rss/search"
            busca = [URLQueryItem(name: "q", value: ["\"\(lugar)\"", t.palavra, "when:7d"].compactMap { $0 }.joined(separator: " "))]
        } else if let codigo = t.codigo {
            c?.path = "/rss/headlines/section/topic/\(codigo)"
        }
        c?.queryItems = busca + [URLQueryItem(name: "hl", value: "pt-BR"), URLQueryItem(name: "gl", value: "BR"),
                                 URLQueryItem(name: "ceid", value: "BR:pt-419")]
        return c?.url
    }

    static func ler(_ dados: Data) -> [Noticia] { LeitorRSS.ler(dados) }

    static func haQuanto(_ d: Date?) -> String? {
        guard let d else { return nil }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.unitsStyle = .short
        return f.localizedString(for: min(d, Date()), relativeTo: Date())
    }
}

/// Lê o RSS: título, link, data e veículo de cada manchete, das mais novas pras mais velhas.
private final class LeitorRSS: NSObject, XMLParserDelegate {
    private var itens: [Noticia] = []
    private var item: [String: String]?
    private var campo = ""

    private static let datas: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    static func ler(_ dados: Data) -> [Noticia] {
        let leitor = LeitorRSS()
        let parser = XMLParser(data: dados)
        parser.delegate = leitor
        parser.parse()
        var vistas = Set<String>() // a mesma manchete às vezes vem de dois veículos
        let unicas = leitor.itens.filter { vistas.insert($0.titulo).inserted }
        return Array(unicas.sorted { ($0.data ?? .distantPast) > ($1.data ?? .distantPast) }.prefix(20))
    }

    func parser(_ parser: XMLParser, didStartElement nome: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if nome == "item" { item = [:] }
        campo = nome
    }

    func parser(_ parser: XMLParser, foundCharacters texto: String) {
        guard item != nil, ["title", "link", "pubDate", "source"].contains(campo) else { return }
        item?[campo, default: ""] += texto
    }

    func parser(_ parser: XMLParser, didEndElement nome: String, namespaceURI: String?, qualifiedName: String?) {
        campo = ""
        guard nome == "item", let i = item else { return }
        item = nil
        let limpo = { (chave: String) in (i[chave] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let fonte = limpo("source")
        var titulo = limpo("title")
        if !fonte.isEmpty, titulo.hasSuffix(" - \(fonte)") { titulo = String(titulo.dropLast(fonte.count + 3)) }
        guard !titulo.isEmpty, let link = URL(string: limpo("link")) else { return }
        itens.append(Noticia(titulo: titulo, fonte: fonte, link: link, data: Self.datas.date(from: limpo("pubDate"))))
    }
}

/// Previsão do MET Norway (instituto de meteorologia da Noruega): grátis, sem chave e liberada até pra uso comercial,
/// pedindo só o crédito e um User-Agent que diga quem é o app.
enum Previsao {
    struct Dia: Identifiable {
        let id: Date
        let min: Double
        let max: Double
        let simbolo: String
    }

    struct Agora {
        let cidade: String
        let temp: Double
        let simbolo: String
        let umidade: Double?
        let ventoKmh: Double?
        let chuvaMm: Double? // na próxima hora
        let min24: Double
        let max24: Double
        let dias: [Dia]
    }

    private struct Resposta: Decodable {
        struct Props: Decodable { let timeseries: [Ponto] }
        struct Ponto: Decodable { let time: Date; let data: Dados }
        struct Dados: Decodable { let instant: Instante; let next_1_hours: Bloco?; let next_6_hours: Bloco? }
        struct Instante: Decodable { let details: Medidas }
        struct Medidas: Decodable { let air_temperature: Double?; let relative_humidity: Double?; let wind_speed: Double? }
        struct Bloco: Decodable { let summary: Resumo; let details: Chuva? }
        struct Resumo: Decodable { let symbol_code: String }
        struct Chuva: Decodable { let precipitation_amount: Double? }
        let properties: Props
    }

    static func buscar(lat: Double, lon: Double, cidade: String, pronto: @escaping (Agora?) -> Void) {
        var c = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/compact")
        c?.queryItems = [URLQueryItem(name: "lat", value: String(format: "%.4f", lat)), // o MET pede no máximo 4 casas
                         URLQueryItem(name: "lon", value: String(format: "%.4f", lon))]
        guard let url = c?.url else { return pronto(nil) }
        var pedido = URLRequest(url: url)
        let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        pedido.setValue("Coruja-SBRLogic/\(versao) github.com/SBRLogic/coruja-sbrlogic", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: pedido) { dados, resposta, _ in
            guard let dados, (resposta as? HTTPURLResponse)?.statusCode == 200 else { return pronto(nil) }
            pronto(ler(dados, cidade: cidade))
        }.resume()
    }

    static func ler(_ dados: Data, cidade: String, agora: Date = Date()) -> Agora? {
        let leitor = JSONDecoder()
        leitor.dateDecodingStrategy = .iso8601
        guard let pontos = try? leitor.decode(Resposta.self, from: dados).properties.timeseries,
              let atual = pontos.last(where: { $0.time <= agora }) ?? pontos.first,
              let temp = atual.data.instant.details.air_temperature else { return nil }
        let proximas = pontos.filter { $0.time >= atual.time && $0.time < agora.addingTimeInterval(86_400) }
            .compactMap(\.data.instant.details.air_temperature)
        let cal = Calendar.current
        let hoje = cal.startOfDay(for: agora)
        let dias = Dictionary(grouping: pontos) { cal.startOfDay(for: $0.time) }
            .filter { $0.key > hoje }
            .sorted { $0.key < $1.key }
            .prefix(4)
            .compactMap { dia, ps -> Dia? in
                let temps = ps.compactMap(\.data.instant.details.air_temperature)
                guard let menor = temps.min(), let maior = temps.max() else { return nil }
                // o resumo das 6 horas que começam mais perto do meio-dia diz como vai ser o dia
                let meioDia = ps.min { abs(cal.component(.hour, from: $0.time) - 12) < abs(cal.component(.hour, from: $1.time) - 12) }
                let simbolo = meioDia?.data.next_6_hours?.summary.symbol_code ?? meioDia?.data.next_1_hours?.summary.symbol_code
                return Dia(id: dia, min: menor, max: maior, simbolo: simbolo ?? "cloudy")
            }
        let d = atual.data
        return Agora(cidade: cidade, temp: temp,
                     simbolo: d.next_1_hours?.summary.symbol_code ?? d.next_6_hours?.summary.symbol_code ?? "cloudy",
                     umidade: d.instant.details.relative_humidity,
                     ventoKmh: d.instant.details.wind_speed.map { $0 * 3.6 },
                     chuvaMm: d.next_1_hours?.details?.precipitation_amount,
                     min24: proximas.min() ?? temp, max24: proximas.max() ?? temp, dias: dias)
    }

    /// Código do MET (ex.: "partlycloudy_day", "lightrainshowers_night") vira ícone do sistema e nome em português.
    static func icone(_ codigo: String, deDia: Bool = false) -> (simbolo: String, nome: String) {
        let noite = !deDia && codigo.hasSuffix("_night")
        let base = codigo.components(separatedBy: "_").first ?? codigo
        if base.contains("thunder") { return ("cloud.bolt.rain.fill", "Trovoadas") }
        if base.contains("sleet") { return ("cloud.sleet.fill", "Chuva com neve") }
        if base.contains("snow") { return ("cloud.snow.fill", "Neve") }
        if base.hasPrefix("heavyrain") { return ("cloud.heavyrain.fill", "Chuva forte") }
        if base.hasPrefix("lightrain") { return ("cloud.drizzle.fill", "Chuva fraca") }
        if base.hasPrefix("rain") { return ("cloud.rain.fill", "Chuva") }
        switch base {
        case "fog": return ("cloud.fog.fill", "Neblina")
        case "partlycloudy": return (noite ? "cloud.moon.fill" : "cloud.sun.fill", "Parcialmente nublado")
        case "fair": return (noite ? "moon.fill" : "sun.max.fill", "Poucas nuvens")
        case "clearsky": return (noite ? "moon.stars.fill" : "sun.max.fill", "Céu limpo")
        default: return ("cloud.fill", "Nublado")
        }
    }

    static func graus(_ t: Double) -> String { "\(Int(t.rounded()))°" }

    static func diaDaSemana(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "EEE"
        return f.string(from: d).replacingOccurrences(of: ".", with: "").capitalized
    }
}

struct CartaoNoticias: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Picker("", selection: $m.tema) {
                    ForEach(Noticias.temas, id: \.nome) { Text($0.nome).tag($0.nome) }
                }
                .labelsHidden()
                .frame(width: 128)
                TextField("Cidade (opcional)", text: $m.lugar)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { m.mudouLugar() }
                    .help("Digite a cidade e aperte Enter. Em branco, notícias do Brasil todo.")
                Button { m.buscarNoticias() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Atualizar")
            }
            .controlSize(.small)
            if let aviso = m.avisoNoticias {
                Text(aviso).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(m.noticias) { n in
                        Button { NSWorkspace.shared.open(n.link) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(n.titulo).font(.system(size: 12, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                Text([n.fonte, Noticias.haQuanto(n.data)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Abrir no navegador")
                    }
                }
            }
            Text("Manchetes do Google Notícias. Clique pra abrir.").font(.system(size: 9.5)).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct CartaoTempo: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let t = m.tempo, !m.trocandoCidade {
                let agora = Previsao.icone(t.simbolo)
                HStack(spacing: 12) {
                    Image(systemName: agora.simbolo).symbolRenderingMode(.multicolor).font(.system(size: 30))
                        .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5) // nuvem branca no fundo claro
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Previsao.graus(t.temp)).font(.system(size: 28, weight: .semibold))
                        Text(agora.nome).font(.system(size: 12))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(t.cidade).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary)
                        Text("Mín \(Previsao.graus(t.min24)) · máx \(Previsao.graus(t.max24))")
                        if let u = t.umidade { Text("Umidade \(Int(u.rounded()))%") }
                        if let v = t.ventoKmh { Text("Vento \(Int(v.rounded())) km/h") }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                if let mm = t.chuvaMm, mm > 0 {
                    Label("Chuva na próxima hora: \(String(format: "%.1f", mm).replacingOccurrences(of: ".", with: ",")) mm",
                          systemImage: "drop.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                }
                HStack(spacing: 0) {
                    ForEach(t.dias) { d in
                        VStack(spacing: 3) {
                            Text(Previsao.diaDaSemana(d.id)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                            Image(systemName: Previsao.icone(d.simbolo, deDia: true).simbolo)
                                .symbolRenderingMode(.multicolor).font(.system(size: 15)).frame(height: 18)
                                .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                            HStack(spacing: 3) {
                                Text(Previsao.graus(d.max)).fontWeight(.semibold)
                                Text(Previsao.graus(d.min)).foregroundStyle(.secondary)
                            }
                            .font(.system(size: 10.5))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                HStack {
                    Text("Previsão: MET Norway").font(.system(size: 9.5)).foregroundStyle(.tertiary)
                    Spacer()
                    trocar
                }
            } else if m.temCidade, !m.trocandoCidade {
                Text(m.avisoTempo ?? "Carregando a previsão…").font(.system(size: 11.5)).foregroundStyle(.secondary)
                trocar
            } else {
                Text("De qual cidade você quer ver o tempo?").font(.system(size: 12))
                HStack(spacing: 6) {
                    TextField("Ex.: Campinas, SP", text: $m.cidadeDigitada)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { m.escolherCidade() }
                    Button("OK") { m.escolherCidade() }
                    if m.temCidade { Button("Cancelar") { m.trocandoCidade = false } }
                }
                .controlSize(.small)
                if let aviso = m.avisoTempo {
                    Text(aviso).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var trocar: some View {
        Button("Trocar cidade") {
            m.cidadeDigitada = ""
            m.trocandoCidade = true
        }
        .buttonStyle(.borderless)
        .font(.system(size: 11))
    }
}

// MARK: - Pagamento do Pro (Pix ou cartão)

/// Um pagamento gerado pelo servidor da SBRLogic, esperando cair: Pix (QR code e copia-e-cola) ou cartão (link da Efí).
struct CobrancaPix {
    let txid: String
    let valor: String
    var copiaECola: String?
    var imagem: NSImage?
    var link: URL? // cartão: a página de pagamento da Efí, onde a pessoa digita o cartão
}

/// O servidor de pagamento. Sem endereço no Info.plist, os botões de assinar ficam desligados.
enum Servidor {
    static var base: URL? { (Bundle.main.object(forInfoDictionaryKey: "CorujaServidor") as? String).flatMap(URL.init(string:)) }
    static let preco = "14,90" // o mesmo do servidor (logica.js)
}

extension Coruja {
    var servidorPronto: Bool { Servidor.base != nil }

    /// Pix (QR code aqui mesmo) ou cartão (página da Efí no navegador). Os dois caem no mesmo vigia da licença.
    func gerarPix(cartao: Bool = false) {
        guard let base = Servidor.base else { return }
        let email = emailPix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), email.contains(".") else {
            pixStatus = "Coloque um e-mail válido: a licença fica ligada a ele."
            return
        }
        pixStatus = cartao ? "Abrindo o pagamento com cartão…" : "Gerando o Pix…"
        var pedido = URLRequest(url: base.appendingPathComponent(cartao ? "cartao" : "cobranca"), timeoutInterval: 30)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.httpBody = try? JSONSerialization.data(withJSONObject: ["email": email])
        URLSession.shared.dataTask(with: pedido) { dados, resposta, _ in
            let json = dados.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let ok = (resposta as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async {
                principal {
                    let c = Coruja.shared
                    let copia = json?["copiaECola"] as? String
                    let link = (json?["link"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
                    guard ok, let j = json, let txid = j["txid"] as? String, cartao ? link != nil : copia != nil else {
                        c.pixStatus = (json?["erro"] as? String)
                            ?? (cartao ? "Não consegui abrir o pagamento com cartão agora." : "Não consegui gerar o Pix agora.") + " Tente de novo em instantes."
                        return
                    }
                    let imagem = (j["imagem"] as? String).flatMap { texto -> NSImage? in // "data:image/png;base64,…"
                        Data(base64Encoded: texto.components(separatedBy: ",").last ?? texto).flatMap(NSImage.init(data:))
                    }
                    let valor = (j["valor"] as? String ?? Servidor.preco).replacingOccurrences(of: ".", with: ",")
                    c.pix = CobrancaPix(txid: txid, valor: valor, copiaECola: copia, imagem: imagem, link: link)
                    c.pixStatus = cartao ? "Esperando a aprovação do cartão…" : "Esperando o pagamento…"
                    if let link { NSWorkspace.shared.open(link) }
                    c.vigiarPix()
                }
            }
        }.resume()
    }

    /// Pergunta ao servidor a cada 3 s se o pagamento caiu, mesmo com a tela de planos fechada.
    private func vigiarPix(desde inicio: Date = Date(), cada intervalo: TimeInterval = 3) {
        pixVigia?.invalidate()
        pixVigia = Timer.scheduledTimer(withTimeInterval: intervalo, repeats: true) { _ in
            principal { Coruja.shared.conferirPix(desde: inicio) }
        }
    }

    private func conferirPix(desde inicio: Date) {
        guard let p = pix, let base = Servidor.base,
              var partes = URLComponents(url: base.appendingPathComponent("licenca"), resolvingAgainstBaseURL: false) else {
            pararPix()
            return
        }
        let passou = Date().timeIntervalSince(inicio)
        if passou > (p.link == nil ? 3600 : 3 * 86_400) { // o Pix vale 1 hora; o link do cartão, 3 dias
            pararPix()
            pixStatus = p.link == nil ? "Esse Pix venceu. Gere outro quando quiser." : "Esse link de pagamento venceu. Gere outro quando quiser."
            return
        }
        if p.link != nil, passou > 3600, (pixVigia?.timeInterval ?? 0) < 300 { // cartão em análise: segue, mas sem pressa
            vigiarPix(desde: inicio, cada: 300)
            pixStatus = "O cartão ainda está em análise na Efí. A coruja segue conferindo e libera sozinha quando aprovar."
        }
        partes.queryItems = [URLQueryItem(name: "txid", value: p.txid)]
        guard let url = partes.url else { return }
        URLSession.shared.dataTask(with: url) { dados, _, _ in
            let j = dados.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            guard j?["pago"] as? Bool == true, let token = j?["token"] as? String else { return }
            DispatchQueue.main.async {
                principal {
                    let c = Coruja.shared
                    guard c.pix?.txid == p.txid, c.instalarLicenca(token), let ate = c.licenca?.ate else { return }
                    c.pararPix()
                    c.pixStatus = "Pagamento confirmado! Pro ativo até \(Fmt.data(ate))."
                    Aviso.mandar("Coruja Pro ativo", "Obrigado! Seu Pro vale até \(Fmt.data(ate)).")
                }
            }
        }.resume()
    }

    func pararPix() {
        pixVigia?.invalidate()
        pixVigia = nil
        pix = nil
        pixStatus = nil
    }

    func copiarPix() {
        guard let codigo = pix?.copiaECola else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(codigo, forType: .string)
        pixStatus = "Código copiado. No app do banco: Pix > Pix Copia e Cola."
    }
}

// MARK: - Planos e licença

/// Licença do Pro: um JSON assinado com Ed25519 ("dados.assinatura", em base64url).
/// Quem emite é quem tem a chave privada (hoje, o Keychain de quem publica; depois, o servidor do Pix).
/// A coruja confere com a chave pública daqui, sem precisar de internet.
struct Licenca: Codable {
    let email: String
    let plano: String
    let ate: Date

    var valida: Bool { plano == "pro" && ate > Date() }

    static let chavePublica = "JbHrTroMUVla6zaQPgavI/tl+COScWmdy41vQNcWg7M="

    static func ler(_ token: String, chave: String = chavePublica) -> Licenca? {
        let partes = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard partes.count == 2, let dados = Data(base64URL: String(partes[0])), let assinatura = Data(base64URL: String(partes[1])),
              let bruta = Data(base64Encoded: chave), let publica = try? Curve25519.Signing.PublicKey(rawRepresentation: bruta),
              publica.isValidSignature(assinatura, for: dados) else { return nil }
        let leitor = JSONDecoder()
        leitor.dateDecodingStrategy = .iso8601
        return try? leitor.decode(Licenca.self, from: dados)
    }

    static func emitir(email: String, dias: Int, com privada: Curve25519.Signing.PrivateKey) -> String? {
        let escritor = JSONEncoder()
        escritor.dateEncodingStrategy = .iso8601
        let l = Licenca(email: email, plano: "pro", ate: Date().addingTimeInterval(Double(dias) * 86_400))
        guard let dados = try? escritor.encode(l), let assinatura = try? privada.signature(for: dados) else { return nil }
        return dados.base64URL + "." + assinatura.base64URL
    }

    /// `--emitir-licenca email dias`, com a chave privada chegando pelo stdin (nunca em argumento).
    static func emitirPelaLinhaDeComando(email: String, dias: Int) -> Int32 {
        guard let linha = readLine(), let bruta = Data(base64Encoded: linha.trimmingCharacters(in: .whitespaces)),
              let privada = try? Curve25519.Signing.PrivateKey(rawRepresentation: bruta),
              let token = emitir(email: email, dias: dias, com: privada) else { return 1 }
        print(token)
        return 0
    }
}

extension Data {
    init?(base64URL texto: String) {
        var b = texto.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        self.init(base64Encoded: b)
    }

    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct Planos: View {
    @ObservedObject var c: Coruja

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Planos da Coruja").font(.system(size: 20, weight: .bold))
            HStack(alignment: .top, spacing: 14) {
                plano("Grátis", "Pra sempre", destaque: false, itens: [
                    "Controle da tampa e os 5 modos", "Proteções de bateria e calor",
                    "Saúde da bateria e Modo Pouca Energia", "Mini Monitor de Atividade",
                ])
                plano("Pro", "R$ \(Servidor.preco) por mês, no Pix ou no cartão", destaque: true, itens: [
                    "Tudo do Grátis", "Histórico da bateria", "Ajustes \"Vim do Windows\"", "Tempo e Notícias",
                    "E-mails principais do Outlook (em breve)", "Agenda do dia (em breve)",
                ])
            }
            if let l = c.licenca {
                Label(l.valida ? "Pro ativo até \(Fmt.data(l.ate)) · \(l.email)" : "Sua licença venceu em \(Fmt.data(l.ate)).",
                      systemImage: l.valida ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(l.valida ? Color.green : Color.orange)
                    .font(.system(size: 12.5, weight: .medium))
            }
            pagamento
            VStack(alignment: .leading, spacing: 6) {
                Text("Já tem uma chave de licença?").font(.system(size: 12, weight: .semibold))
                HStack {
                    TextField("Cole a chave aqui", text: $c.chaveDigitada).textFieldStyle(.roundedBorder)
                    Button("Ativar") { c.ativarLicenca() }
                }
                if let erro = c.erroLicenca { Text(erro).font(.system(size: 11)).foregroundStyle(.red) }
            }
            HStack {
                Spacer()
                Button("Fechar") { c.planosAbertos = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 580)
        .onAppear { // renovação: já vem com o e-mail da licença
            if c.emailPix.isEmpty, let e = c.licenca?.email, e.split(separator: "@").last?.contains(".") == true { c.emailPix = e }
        }
    }

    /// Assinar ou renovar: e-mail -> Pix (QR code aqui) ou cartão (página da Efí) -> a coruja espera o pagamento e destrava sozinha.
    @ViewBuilder private var pagamento: some View {
        if let p = c.pix {
            HStack(alignment: .top, spacing: 16) {
                if let img = p.imagem {
                    Image(nsImage: img).interpolation(.none).resizable().frame(width: 150, height: 150)
                        .background(Color.white).cornerRadius(6)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if let link = p.link {
                        Text("Cartão de R$ \(p.valor) · Coruja Pro, 1 mês").font(.system(size: 14, weight: .semibold))
                        Text("Pague na página da Efí que abriu no navegador. A coruja libera sozinha quando o cartão for aprovado.")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button { NSWorkspace.shared.open(link) } label: { Label("Abrir a página de pagamento", systemImage: "creditcard") }
                    } else {
                        Text("Pix de R$ \(p.valor) · Coruja Pro, 1 mês").font(.system(size: 14, weight: .semibold))
                        Text("Abra o app do seu banco, escolha Pix e leia o QR code. Ou copie o código e use o Pix Copia e Cola.")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button { c.copiarPix() } label: { Label("Copiar código Pix", systemImage: "doc.on.doc") }
                    }
                    if let s = c.pixStatus {
                        Label(s, systemImage: "hourglass").font(.system(size: 11.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Cancelar") { c.pararPix() }.controlSize(.small)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.08)))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(c.pro ? "Renovar por mais um mês" : "Assinar o Pro").font(.system(size: 12, weight: .semibold))
                TextField("Seu e-mail (a licença fica ligada a ele)", text: $c.emailPix).textFieldStyle(.roundedBorder)
                HStack {
                    Button { c.gerarPix() } label: { Label("Gerar Pix de R$ \(Servidor.preco)", systemImage: "qrcode") }
                        .buttonStyle(.borderedProminent)
                    Button { c.gerarPix(cartao: true) } label: { Label("Pagar com cartão", systemImage: "creditcard") }
                }
                .disabled(!c.servidorPronto)
                if let s = c.pixStatus {
                    Text(s).font(.system(size: 11.5)).foregroundStyle(s.hasPrefix("Pagamento confirmado") ? Color.green : Color.secondary)
                }
            }
        }
    }

    private func plano(_ nome: String, _ preco: String, destaque: Bool, itens: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(nome).font(.system(size: 16, weight: .bold))
            Text(preco).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Divider()
            ForEach(itens, id: \.self) { item in
                Label(item, systemImage: "checkmark").font(.system(size: 12))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(destaque ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
    }
}
