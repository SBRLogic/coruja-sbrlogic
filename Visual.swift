// Identidade visual da janela grande: noite de coruja.
// Azul-meia-noite com o brilho âmbar dos olhos da coruja, títulos e números em serifa (New York)
// e texto em Avenir Next. Só SwiftUI do macOS 12: gradientes, Canvas e materiais, sem Grid nem Charts.

import AppKit
import SwiftUI

// MARK: - Tokens

enum Estilo {
    static let ambar = Color(red: 0.96, green: 0.71, blue: 0.27)
    static let esmeralda = Color(red: 0.24, green: 0.84, blue: 0.55)
    static let ceuAzul = Color(red: 0.36, green: 0.72, blue: 1.0)
    static let coral = Color(red: 1.0, green: 0.54, blue: 0.40)
    static let alta = Color(red: 0.30, green: 0.85, blue: 0.55)
    static let baixa = Color(red: 1.0, green: 0.42, blue: 0.42)

    enum Peso { case regular, medio, forte }

    static func serif(_ tamanho: CGFloat, _ peso: Font.Weight = .semibold) -> Font {
        .system(size: tamanho, weight: peso, design: .serif)
    }

    static func texto(_ tamanho: CGFloat, _ peso: Peso = .regular) -> Font {
        switch peso {
        case .regular: .custom("AvenirNext-Regular", size: tamanho)
        case .medio: .custom("AvenirNext-Medium", size: tamanho)
        case .forte: .custom("AvenirNext-DemiBold", size: tamanho)
        }
    }

    /// Pessoal em âmbar, dinheiro em esmeralda, notícias e tempo em azul-céu, Mac em coral.
    static func cor(_ grupo: String) -> Color {
        switch grupo {
        case "Pessoal": ambar
        case "Dinheiro": esmeralda
        case "Notícias e tempo": ceuAzul
        default: coral
        }
    }

    /// O céu do cartão do tempo acompanha a previsão: dia, noite, nublado, chuva, neve ou trovoada.
    static func ceu(_ simbolo: String) -> LinearGradient {
        let noite = simbolo.hasSuffix("_night") || simbolo.hasSuffix("_polartwilight")
        let cores: [Color]
        if simbolo.contains("thunder") {
            cores = [rgb(0x2B2F45), rgb(0x585E80)]
        } else if simbolo.contains("snow") || simbolo.contains("sleet") {
            cores = [rgb(0x7D93AE), rgb(0xC6D3E3)]
        } else if simbolo.contains("rain") {
            cores = noite ? [rgb(0x1B2537), rgb(0x3B4C66)] : [rgb(0x3A4E68), rgb(0x6C84A0)]
        } else if simbolo.hasPrefix("cloudy") || simbolo.hasPrefix("fog") {
            cores = noite ? [rgb(0x1E2638), rgb(0x434E66)] : [rgb(0x5D6D84), rgb(0x98A8BD)]
        } else if simbolo.hasPrefix("partlycloudy") {
            cores = noite ? [rgb(0x131D38), rgb(0x3A4870)] : [rgb(0x3E7FC8), rgb(0x9CC0E6)]
        } else {
            cores = noite ? [rgb(0x0C1633), rgb(0x2C3B78)] : [rgb(0x2F86EA), rgb(0x7CC6FC)]
        }
        return LinearGradient(colors: cores, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func rgb(_ hex: UInt32, _ alfa: Double = 1) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alfa)
    }
}

extension CartaoID {
    var cor: Color { Estilo.cor(grupo) }
}

// MARK: - Fundo, vidro e botões

/// Noite com o brilho âmbar no canto da coruja e estrelas miúdas. No modo claro, papel quente.
struct FundoNoite: View {
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let escuro = esquema == .dark
        ZStack {
            LinearGradient(colors: escuro ? [Estilo.rgb(0x0A0F1F), Estilo.rgb(0x121A33), Estilo.rgb(0x0C1124)]
                                          : [Estilo.rgb(0xF8F3EA), Estilo.rgb(0xEFE7D7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Estilo.ambar.opacity(escuro ? 0.20 : 0.16), .clear],
                           center: UnitPoint(x: 0.05, y: 0.0), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Estilo.ceuAzul.opacity(escuro ? 0.10 : 0.06), .clear],
                           center: UnitPoint(x: 0.96, y: 1.0), startRadius: 0, endRadius: 620)
            if escuro {
                Canvas { contexto, tamanho in
                    var semente: UInt64 = 0x5EED_C0A5
                    func sorteio() -> Double {
                        semente = semente &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                        return Double(semente >> 33) / Double(1 << 31)
                    }
                    for _ in 0..<90 {
                        let x = sorteio() * tamanho.width
                        let y = sorteio() * tamanho.height * 0.55
                        let r = 0.5 + sorteio() * 1.1
                        contexto.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                                      with: .color(.white.opacity(0.08 + sorteio() * 0.25)))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// Vidro dos cartões: base translúcida, brilho da cor do assunto no canto e borda clara em cima.
struct Vidro: ViewModifier {
    @Environment(\.colorScheme) private var esquema
    var cor: Color
    var destaque = false

    func body(content: Content) -> some View {
        let escuro = esquema == .dark
        let forma = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return content.background(
            ZStack {
                forma.fill(escuro ? Color.white.opacity(0.045) : Color.white.opacity(0.74))
                forma.fill(RadialGradient(colors: [cor.opacity(escuro ? 0.17 : 0.13), .clear],
                                          center: .topLeading, startRadius: 0, endRadius: 280))
                forma.strokeBorder(LinearGradient(colors: [Color.white.opacity(escuro ? (destaque ? 0.24 : 0.13) : 0.95),
                                                           Color.white.opacity(escuro ? 0.03 : 0.45)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: .black.opacity(escuro ? 0.32 : 0.08), radius: destaque ? 22 : 15, y: destaque ? 10 : 6)
        )
    }
}

extension View {
    func vidro(_ cor: Color, destaque: Bool = false) -> some View { modifier(Vidro(cor: cor, destaque: destaque)) }

    /// Entrada dos cartões ao abrir a janela: sobem e aparecem um depois do outro.
    func revelar(_ visivel: Bool, ordem: Int) -> some View {
        opacity(visivel ? 1 : 0)
            .offset(y: visivel ? 0 : 14)
            .animation(.spring(response: 0.55, dampingFraction: 0.85).delay(0.05 * Double(ordem)), value: visivel)
    }
}

struct BotaoVidro: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Estilo.texto(12.5, .medio))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
            .contentShape(Capsule())
    }
}

struct BotaoAmbar: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Estilo.texto(12.5, .forte))
            .foregroundColor(Color.black.opacity(0.82))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(LinearGradient(colors: [Estilo.ambar, Estilo.rgb(0xE8962E)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: Estilo.ambar.opacity(0.35), radius: configuration.isPressed ? 2 : 8, y: 3)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
    }
}

/// O quadradinho colorido do assunto, no título de cada cartão.
struct Chip: View {
    let icone: String
    let cor: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(LinearGradient(colors: [cor, cor.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 28, height: 28)
            .overlay(Image(systemName: icone).font(.system(size: 13, weight: .semibold)).foregroundColor(Color.black.opacity(0.72)))
            .shadow(color: cor.opacity(0.35), radius: 6, y: 2)
    }
}

/// Estado vazio com cara de recado, em vez de um espaço em branco.
struct Vazio: View {
    let icone: String
    let titulo: String
    var texto: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icone)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 20))
                .foregroundColor(Estilo.ambar)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Estilo.ambar.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(Estilo.serif(15))
                if let texto {
                    Text(texto).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Gráfico miúdo de linha (dólar nos últimos dias).
struct Faisca: View {
    let valores: [Double]
    let cor: Color

    var body: some View {
        GeometryReader { g in
            let minimo = valores.min() ?? 0
            let faixa = max((valores.max() ?? 1) - minimo, 0.0001)
            let pontos = valores.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(valores.count - 1, 1)),
                        y: g.size.height * (0.07 + 0.86 * (1 - CGFloat((v - minimo) / faixa))))
            }
            ZStack {
                Path { p in
                    guard let primeiro = pontos.first, let ultimo = pontos.last else { return }
                    p.move(to: CGPoint(x: primeiro.x, y: g.size.height))
                    pontos.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: ultimo.x, y: g.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [cor.opacity(0.28), cor.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in p.addLines(pontos) }
                    .stroke(cor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                if let ultimo = pontos.last {
                    Circle().fill(cor).frame(width: 6, height: 6).position(ultimo)
                }
            }
        }
    }
}

// MARK: - Topo: saudação e destaques do dia

enum Saudacao {
    static func agora(_ d: Date) -> String {
        let hora = Calendar.current.component(.hour, from: d)
        let periodo = (5..<12).contains(hora) ? "Bom dia" : (12..<18).contains(hora) ? "Boa tarde" : "Boa noite"
        let nome = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return nome.isEmpty ? "\(periodo)." : "\(periodo), \(nome)."
    }

    static func dia(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "pt_BR")))
    }
}

/// As pílulas do topo: tempo, dólar e o próximo compromisso (ou feriado).
struct Destaques: View {
    @ObservedObject var m: Mural
    @ObservedObject var contas: Contas

    var body: some View {
        HStack(spacing: 8) {
            if let t = m.tempo {
                pilula {
                    Image(systemName: Previsao.icone(t.simbolo).simbolo).symbolRenderingMode(.multicolor)
                    Text("\(Previsao.graus(t.temp)) \(t.cidade.components(separatedBy: ",")[0])")
                }
            }
            if let d = m.cotacoes.first(where: { $0.codigo == "USD" }) {
                pilula {
                    Text("Dólar \(Mural.reais(d.valor))")
                    Text(Mural.variacao(d.variacao)).foregroundColor(d.variacao >= 0 ? Estilo.alta : Estilo.baixa)
                }
            }
            if let e = contas.eventos.first(where: { !$0.diaTodo && $0.fim > Date() }) {
                pilula {
                    Image(systemName: "calendar").foregroundColor(Estilo.ambar)
                    Text("\(Contas.quando(e.inicio))\(Fmt.hora(e.inicio)) \(Mural.curto(e.titulo, 20))")
                }
            } else if let f = m.feriados.first {
                pilula {
                    Image(systemName: "flag.fill").foregroundColor(Estilo.ambar)
                    Text("\(Mural.curto(f.nome, 18)) \(Mural.faltam(f.data))")
                }
            }
        }
    }

    private func pilula<V: View>(@ViewBuilder _ conteudo: () -> V) -> some View {
        HStack(spacing: 6) { conteudo() }
            .font(Estilo.texto(12, .medio))
            .lineLimit(1)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.09), lineWidth: 1))
    }
}

// MARK: - Cartão

/// Cartão da janela: chip do assunto, título em serifa e o conteúdo. Sem Pro, o conteúdo fica embaçado com um cadeado.
struct Cartao<Conteudo: View>: View {
    @ObservedObject var c: Coruja
    @ObservedObject var m = Mural.shared
    let id: CartaoID
    @ViewBuilder let conteudo: () -> Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Chip(icone: id.icone, cor: id.cor)
                Text(id.titulo).font(Estilo.serif(16.5))
                Spacer()
                if !c.pro {
                    Label("PRO", systemImage: "lock.fill")
                        .font(Estilo.texto(10, .forte))
                        .foregroundColor(Estilo.ambar)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Estilo.ambar.opacity(0.15)))
                }
            }
            corpo
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .vidro(id.cor, destaque: m.sobre == id)
        .onHover { dentro in
            withAnimation(.easeOut(duration: 0.15)) {
                if dentro { m.sobre = id } else if m.sobre == id { m.sobre = nil }
            }
        }
    }

    private var corpo: some View {
        ZStack {
            conteudo()
                .disabled(!c.pro)
                .blur(radius: c.pro ? 0 : 7)
                .opacity(c.pro ? 1 : 0.35)
            if !c.pro {
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 18)).foregroundColor(Estilo.ambar)
                    Text("Faz parte do Pro").font(Estilo.serif(14))
                    Button("Conhecer o Pro") { c.planosAbertos = true }.buttonStyle(BotaoAmbar())
                }
                .padding(16)
                .vidro(Estilo.ambar)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Cartões

struct CartaoTempo: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let t = m.tempo, !m.trocandoCidade {
                let agora = Previsao.icone(t.simbolo)
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Estilo.ceu(t.simbolo))
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(t.cidade).font(Estilo.texto(12, .medio)).foregroundColor(.white.opacity(0.85)).lineLimit(1)
                            Text(Previsao.graus(t.temp)).font(Estilo.serif(52, .regular)).foregroundColor(.white)
                            Text(agora.nome).font(Estilo.texto(13, .medio)).foregroundColor(.white.opacity(0.92))
                        }
                        Spacer()
                        Image(systemName: agora.simbolo)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 50))
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                HStack(spacing: 6) {
                    dado("arrow.down", "Mín", Previsao.graus(t.min24))
                    dado("arrow.up", "Máx", Previsao.graus(t.max24))
                    if let u = t.umidade { dado("humidity", "Umidade", "\(Int(u.rounded()))%") }
                    if let v = t.ventoKmh { dado("wind", "Vento", "\(Int(v.rounded())) km/h") }
                }
                if let mm = t.chuvaMm, mm > 0 {
                    Label("Chuva na próxima hora: \(String(format: "%.1f", mm).replacingOccurrences(of: ".", with: ",")) mm", systemImage: "drop.fill")
                        .font(Estilo.texto(11.5, .medio))
                        .foregroundColor(Estilo.ceuAzul)
                }
                HStack(spacing: 6) {
                    ForEach(t.dias) { d in
                        VStack(spacing: 4) {
                            Text(Previsao.diaDaSemana(d.id)).font(Estilo.texto(11, .medio)).foregroundStyle(.secondary)
                            Image(systemName: Previsao.icone(d.simbolo, deDia: true).simbolo)
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 17))
                                .frame(height: 20)
                            HStack(spacing: 3) {
                                Text(Previsao.graus(d.max)).font(Estilo.texto(11.5, .forte))
                                Text(Previsao.graus(d.min)).font(Estilo.texto(11.5)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                    }
                }
                HStack {
                    Text("Previsão: MET Norway").font(Estilo.texto(10)).foregroundStyle(.tertiary)
                    Spacer()
                    trocar
                }
            } else if m.temCidade, !m.trocandoCidade {
                Vazio(icone: "cloud.sun.fill", titulo: m.avisoTempo == nil ? "Carregando a previsão…" : "Sem previsão agora", texto: m.avisoTempo)
                trocar
            } else {
                Text("De qual cidade você quer ver o tempo?").font(Estilo.serif(15))
                HStack(spacing: 6) {
                    TextField("Ex.: Campinas, SP", text: $m.cidadeDigitada)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { m.escolherCidade() }
                    Button("OK") { m.escolherCidade() }
                    if m.temCidade { Button("Cancelar") { m.trocandoCidade = false } }
                }
                .controlSize(.small)
                if let aviso = m.avisoTempo {
                    Text(aviso).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func dado(_ icone: String, _ nome: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(nome, systemImage: icone).font(Estilo.texto(10)).foregroundStyle(.secondary)
            Text(valor).font(Estilo.texto(13, .forte))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var trocar: some View {
        Button("Trocar cidade") {
            m.cidadeDigitada = ""
            m.trocandoCidade = true
        }
        .buttonStyle(.borderless)
        .font(Estilo.texto(11, .medio))
    }
}

struct CartaoDinheiro: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if m.cotacoes.isEmpty {
                Vazio(icone: "brazilianrealsign.circle", titulo: m.avisoDinheiro == nil ? "Carregando as cotações…" : "Sem cotação agora", texto: m.avisoDinheiro)
            }
            ForEach(m.cotacoes, id: \.codigo) { q in
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Text(simbolo(q.codigo))
                            .font(Estilo.serif(q.codigo == "USD" ? 11 : 14, .bold))
                            .foregroundColor(Estilo.esmeralda)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Estilo.esmeralda.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(q.nome).font(Estilo.texto(13, .medio))
                            Text("\(q.codigo)/BRL").font(Estilo.texto(10)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Mural.reais(q.valor, casas: q.codigo == "BTC" ? 0 : 2)).font(Estilo.serif(18)).monospacedDigit()
                        Text(Mural.variacao(q.variacao))
                            .font(Estilo.texto(11, .forte))
                            .monospacedDigit()
                            .foregroundColor(q.variacao >= 0 ? Estilo.alta : Estilo.baixa)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((q.variacao >= 0 ? Estilo.alta : Estilo.baixa).opacity(0.15)))
                    }
                    if q.codigo == "USD", m.historicoDolar.count > 2 {
                        Faisca(valores: m.historicoDolar,
                               cor: (m.historicoDolar.last ?? 0) >= (m.historicoDolar.first ?? 0) ? Estilo.alta : Estilo.baixa)
                            .frame(height: 38)
                            .padding(.leading, 42)
                    }
                }
            }
            if !m.indicadores.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Mural.nomesIndicadores, id: \.self) { nome in
                        VStack(spacing: 2) {
                            Text(nome.uppercased()).font(Estilo.texto(9.5, .forte)).foregroundStyle(.secondary)
                            Text(m.indicadores[nome] ?? "…").font(Estilo.serif(17)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
                    }
                }
            }
            Text("Cotações: AwesomeAPI · dólar nos últimos 15 dias · Selic, CDI e IPCA: Banco Central")
                .font(Estilo.texto(10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func simbolo(_ codigo: String) -> String { codigo == "USD" ? "US$" : codigo == "EUR" ? "€" : "₿" }
}

struct CartaoFeriados: View {
    @ObservedObject var m: Mural
    @Environment(\.colorScheme) private var esquema
    private let br = Locale(identifier: "pt_BR")
    private var tom: Color { esquema == .dark ? Estilo.ambar : Estilo.rgb(0xB8690A) } // âmbar mais escuro no claro, pra ler

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if m.feriados.isEmpty {
                Vazio(icone: "flag", titulo: m.avisoFeriados == nil ? "Carregando os feriados…" : "Sem feriados agora", texto: m.avisoFeriados)
            }
            ForEach(Array(m.feriados.prefix(3).enumerated()), id: \.element.id) { i, f in
                HStack(spacing: 12) {
                    VStack(spacing: 0) {
                        Text(f.data.formatted(.dateTime.month(.abbreviated).locale(br)).replacingOccurrences(of: ".", with: "").uppercased())
                            .font(Estilo.texto(9.5, .forte))
                            .foregroundColor(tom)
                        Text(f.data.formatted(.dateTime.day().locale(br))).font(Estilo.serif(20, .bold))
                    }
                    .frame(width: 46, height: 48)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Estilo.ambar.opacity(i == 0 ? 0.20 : 0.09)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.nome).font(Estilo.texto(13.5, .medio)).lineLimit(1)
                        Text(f.data.formatted(.dateTime.weekday(.wide).locale(br)).capitalized).font(Estilo.texto(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    contagem(f.data, destaque: i == 0)
                }
            }
            Text("Feriados nacionais · BrasilAPI").font(Estilo.texto(10)).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func contagem(_ d: Date, destaque: Bool) -> some View {
        let dias = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0
        if dias <= 1 {
            Text(dias <= 0 ? "hoje" : "amanhã").font(Estilo.serif(15)).foregroundColor(tom)
        } else {
            VStack(alignment: .trailing, spacing: -2) {
                Text("\(dias)").font(Estilo.serif(destaque ? 24 : 19)).foregroundColor(destaque ? tom : .primary)
                Text("dias").font(Estilo.texto(10)).foregroundStyle(.secondary)
            }
        }
    }
}

struct CartaoLembretes: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 16)).foregroundColor(Estilo.ambar)
                TextField("Anotar um lembrete e apertar Enter", text: $m.novoLembrete)
                    .textFieldStyle(.plain)
                    .font(Estilo.texto(13))
                    .onSubmit { m.adicionarLembrete() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
            if m.lembretes.isEmpty {
                Vazio(icone: "checklist", titulo: "Nada pendente", texto: "O que você anotar fica só no seu Mac.")
            } else {
                VStack(alignment: .leading, spacing: 9) {
                        ForEach(m.lembretes) { l in
                            Button { withAnimation(.easeOut(duration: 0.15)) { m.alternarLembrete(l.id) } } label: {
                                HStack(alignment: .top, spacing: 9) {
                                    ZStack {
                                        Circle().strokeBorder(l.feito ? Estilo.ambar : Color.secondary.opacity(0.6), lineWidth: 1.5)
                                        if l.feito { Circle().fill(Estilo.ambar).padding(3.5) }
                                    }
                                    .frame(width: 17, height: 17)
                                    .padding(.top, 1)
                                    Text(l.texto)
                                        .font(Estilo.texto(13))
                                        .strikethrough(l.feito)
                                        .foregroundColor(l.feito ? .secondary : .primary)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                }
                if m.lembretes.contains(where: \.feito) {
                    Button("Limpar os feitos") { withAnimation { m.limparFeitos() } }
                        .buttonStyle(.borderless)
                        .font(Estilo.texto(11, .medio))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct CartaoNoticias: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                Text(aviso).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(m.noticias.prefix(6).enumerated()), id: \.element.id) { i, n in
                        Button { NSWorkspace.shared.open(n.link) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.titulo)
                                    .font(i == 0 ? Estilo.serif(16.5) : Estilo.texto(12.5, .medio))
                                    .lineLimit(i == 0 ? 3 : 2)
                                    .multilineTextAlignment(.leading)
                                Text([n.fonte, Noticias.haQuanto(n.data)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").uppercased())
                                    .font(Estilo.texto(9.5, .forte))
                                    .foregroundColor(i == 0 ? Estilo.ceuAzul : .secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Abrir no navegador")
                        if i == 0 { Divider().opacity(0.5) }
                    }
            }
            Text("Manchetes do Google Notícias. Clique pra abrir.").font(Estilo.texto(10)).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Antes da primeira conta: recado, botões de conectar e a garantia de privacidade.
struct SemConta: View {
    @ObservedObject var contas: Contas
    let icone: String
    let titulo: String
    let texto: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Vazio(icone: icone, titulo: titulo, texto: texto)
            ConectarContas(contas: contas)
            if let aviso = contas.aviso {
                Text(aviso).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Label("O login é na página da Microsoft ou do Google. A Coruja só lê, e nada passa pelo servidor da SBRLogic.", systemImage: "lock.shield")
                .font(Estilo.texto(10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct CartaoEmails: View {
    @ObservedObject var contas: Contas

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if contas.contas.isEmpty {
                SemConta(contas: contas, icone: "envelope.open", titulo: "Seus e-mails que importam",
                         texto: "Conecte o Outlook ou o Gmail e veja os mais recentes da caixa principal, com os não lidos em destaque.")
            } else {
                if let aviso = contas.aviso {
                    Text(aviso).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if contas.emails.isEmpty {
                    Vazio(icone: "tray.fill", titulo: contas.carregandoEmails ? "Carregando os e-mails…" : "Caixa vazia",
                          texto: contas.carregandoEmails ? nil : "Nada na caixa principal.")
                } else {
                    let naoLidos = contas.emails.filter { !$0.lido }.count
                    Text(naoLidos == 0 ? "TUDO LIDO" : naoLidos == 1 ? "1 NÃO LIDO" : "\(naoLidos) NÃO LIDOS")
                        .font(Estilo.texto(10, .forte))
                        .foregroundColor(naoLidos == 0 ? .secondary : Estilo.ambar)
                    VStack(alignment: .leading, spacing: 11) {
                            ForEach(contas.emails.prefix(6)) { e in
                                Button { if let l = e.link { NSWorkspace.shared.open(l) } } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        Text(iniciais(e.de))
                                            .font(Estilo.texto(12, .forte))
                                            .foregroundColor(.white)
                                            .frame(width: 32, height: 32)
                                            .background(Circle().fill(corDe(e.de)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack {
                                                Text(e.de).font(Estilo.texto(13, e.lido ? .medio : .forte))
                                                    .foregroundColor(e.lido ? .secondary : .primary)
                                                    .lineLimit(1)
                                                Spacer(minLength: 6)
                                                if !e.lido { Circle().fill(Estilo.ambar).frame(width: 7, height: 7) }
                                                Text(Noticias.haQuanto(e.data) ?? "").font(Estilo.texto(10.5)).foregroundStyle(.secondary)
                                            }
                                            Text(e.assunto).font(Estilo.texto(12, e.lido ? .regular : .medio))
                                                .foregroundColor(e.lido ? .secondary : .primary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Abrir no \(e.provedor.nome)")
                            }
                    }
                }
                RodapeContas(contas: contas)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func iniciais(_ nome: String) -> String {
        let partes = nome.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" }).prefix(2)
        return partes.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    private func corDe(_ nome: String) -> Color {
        let paleta = [Estilo.coral, Estilo.ambar, Estilo.esmeralda, Estilo.ceuAzul, Estilo.rgb(0xF28DB2), Estilo.rgb(0x8E9BFF)]
        return paleta[nome.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) % 9973 } % paleta.count].opacity(0.88)
    }
}

struct CartaoAgenda: View {
    @ObservedObject var contas: Contas

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if contas.contas.isEmpty {
                SemConta(contas: contas, icone: "calendar", titulo: "Seu dia num olhar",
                         texto: "Conecte o Outlook ou o Gmail e veja os compromissos da semana, com o link da reunião a um clique.")
            } else {
                let agora = Date()
                let lista = Array(contas.eventos.filter { $0.fim > agora }.prefix(8))
                let proximo = lista.first { !$0.diaTodo }
                if let aviso = contas.aviso {
                    Text(aviso).font(Estilo.texto(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if lista.isEmpty {
                    Vazio(icone: "moon.stars.fill", titulo: contas.carregandoAgenda ? "Carregando a agenda…" : "Semana livre",
                          texto: contas.carregandoAgenda ? nil : "Nenhum compromisso nos próximos 7 dias.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lista.enumerated()), id: \.element.id) { i, e in
                            if i == 0 || !Calendar.current.isDate(e.inicio, inSameDayAs: lista[i - 1].inicio) {
                                Text(Contas.rotuloDia(e.inicio))
                                    .font(Estilo.texto(10, .forte))
                                    .foregroundColor(Calendar.current.isDateInToday(e.inicio) ? Estilo.ambar : .secondary)
                                    .padding(.top, i == 0 ? 0 : 8)
                            }
                            linha(e, proximo: e.id == proximo?.id, agora: agora)
                        }
                    }
                }
                RodapeContas(contas: contas)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func linha(_ e: Evento, proximo: Bool, agora: Date) -> some View {
        Button { if let l = e.link { NSWorkspace.shared.open(l) } } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(e.diaTodo ? "Dia" : Fmt.hora(e.inicio)).font(Estilo.serif(14)).monospacedDigit()
                    Text(e.diaTodo ? "todo" : Fmt.hora(e.fim)).font(Estilo.texto(10.5)).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(width: 48, alignment: .trailing)
                RoundedRectangle(cornerRadius: 2).fill(e.provedor.cor).frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(e.titulo).font(Estilo.texto(13, .medio)).lineLimit(2).multilineTextAlignment(.leading)
                        if proximo {
                            Text(e.inicio <= agora ? "AGORA" : "PRÓXIMO")
                                .font(Estilo.texto(9, .forte))
                                .foregroundColor(.black.opacity(0.8))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Estilo.ambar))
                        }
                    }
                    if let lugar = e.lugar {
                        Label(lugar, systemImage: lugar == "Reunião online" ? "video.fill" : "mappin")
                            .font(Estilo.texto(11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(!e.diaTodo && e.fim < agora ? 0.45 : 1) // já passou
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(e.lugar == "Reunião online" ? "Entrar na reunião" : "Abrir no \(e.provedor.nome)")
    }
}

struct CartaoSaude: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let s = m.saude {
                HStack(spacing: 10) {
                    // O coração bate no ritmo do último batimento que o relógio mandou
                    TimelineView(.periodic(from: .now, by: 0.08)) { contexto in
                        let fase = contexto.date.timeIntervalSinceReferenceDate * (s.batimento ?? 60) / 60
                        let batida = max(0, sin(fase * 2 * .pi))
                        Image(systemName: "heart.fill")
                            .font(.system(size: 26))
                            .foregroundColor(Estilo.baixa)
                            .scaleEffect(1 + 0.14 * batida * batida)
                            .shadow(color: Estilo.baixa.opacity(0.4), radius: 8)
                    }
                    .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(s.batimento.map { "\(Int($0.rounded()))" } ?? "–").font(Estilo.serif(40, .regular))
                            + Text(" bpm").font(Estilo.texto(13, .medio))
                        Text("Último batimento").font(Estilo.texto(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    bloco("Em repouso", s.repouso.map { "\(Int($0.rounded())) bpm" }, "heart.circle")
                    bloco("Passos hoje", s.passos.map { Int($0.rounded()).formatted(.number.locale(Locale(identifier: "pt_BR"))) }, "figure.walk")
                    bloco("Sono", s.sonoMin.map { String(format: "%dh%02d", Int($0) / 60, Int($0) % 60) }, "bed.double.fill")
                }
                Text(s.atualizado.flatMap { Noticias.haQuanto($0) }.map { "Atualizado \($0) pelo atalho do iPhone" } ?? "Do atalho Coruja Saúde do iPhone")
                    .font(Estilo.texto(10))
                    .foregroundStyle(.tertiary)
            } else {
                Vazio(icone: "heart.text.square", titulo: "Seu relógio na Coruja",
                      texto: "Crie no iPhone o atalho Coruja Saúde: ele grava batimentos, passos e sono no iCloud Drive, e a Coruja mostra aqui.")
                Button { NSWorkspace.shared.open(URL(string: "https://github.com/SBRLogic/coruja-sbrlogic#sa%C3%BAde-pelo-iphone")!) } label: {
                    Label("Ver o passo a passo", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(BotaoVidro())
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func bloco(_ nome: String, _ valor: String?, _ icone: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(nome, systemImage: icone).font(Estilo.texto(10)).foregroundStyle(.secondary)
            Text(valor ?? "–").font(Estilo.serif(17)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

struct CartaoFones: View {
    @ObservedObject var m: Mural

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if m.acessorios.isEmpty {
                Vazio(icone: "airpodspro", titulo: m.acessoriosLidos ? "Nada conectado agora" : "Procurando…",
                      texto: m.acessoriosLidos ? "Conecte os AirPods (ou mouse e teclado Bluetooth) ao Mac pra ver a bateria aqui." : nil)
            }
            ForEach(m.acessorios) { a in
                HStack(spacing: 12) {
                    Image(systemName: icone(a))
                        .font(.system(size: 19))
                        .foregroundColor(Estilo.coral)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Estilo.coral.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(a.nome).font(Estilo.texto(13, .medio)).lineLimit(1)
                        if a.baterias.isEmpty {
                            Text("Conectado").font(Estilo.texto(11)).foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 12) { ForEach(a.baterias) { nivel($0) } }
                        }
                    }
                    Spacer()
                }
            }
            HStack {
                Text("Bateria informada pelo macOS").font(Estilo.texto(10)).foregroundStyle(.tertiary)
                Spacer()
                Button { m.buscarAcessorios() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Atualizar")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func nivel(_ b: Bateria) -> some View {
        let cor = b.nivel > 50 ? Estilo.alta : b.nivel > 20 ? Estilo.ambar : Estilo.baixa
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(b.rotulo).font(Estilo.texto(10)).foregroundStyle(.secondary)
                Text("\(b.nivel)%").font(Estilo.texto(11, .forte)).monospacedDigit()
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08)).frame(width: 64, height: 5)
                Capsule().fill(cor).frame(width: 64 * CGFloat(min(max(b.nivel, 0), 100)) / 100, height: 5)
            }
        }
    }

    private func icone(_ a: Acessorio) -> String {
        let nome = a.nome.lowercased()
        let tipo = a.tipo.lowercased()
        if nome.contains("airpods pro") { return "airpodspro" }
        if nome.contains("airpods max") { return "airpodsmax" }
        if nome.contains("airpods") { return "airpods" }
        if tipo.contains("mouse") { return "magicmouse" }
        if tipo.contains("keyboard") { return "keyboard" }
        if tipo.contains("head") { return "headphones" }
        return "dot.radiowaves.left.and.right"
    }
}
