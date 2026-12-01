import SwiftUI
import ChessKit

/// Colores y piezas de interfaz al estilo Duolingo: paneles de corrección de color,
/// jugadas en «fichas» con su pieza y botones gruesos con relieve.
enum Duo {
    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    static let verde = c(88, 204, 2)
    static let verdeOscuro = c(70, 163, 2)
    static let verdeFondo = c(215, 255, 184)
    static let rojo = c(255, 75, 75)
    static let rojoOscuro = c(234, 43, 43)
    static let rojoFondo = c(255, 223, 224)
    static let naranja = c(255, 150, 0)
    static let naranjaOscuro = c(205, 112, 0)
    static let naranjaFondo = c(255, 240, 213)
    static let azul = c(28, 176, 246)
    static let azulOscuro = c(24, 153, 214)
    static let azulFondo = c(221, 244, 255)
    static let gris = c(229, 229, 229)
    static let grisOscuro = c(175, 175, 175)
}

enum TonoDuo {
    case acierto, aviso, fallo, info

    var principal: Color {
        switch self {
        case .acierto: Duo.verde
        case .aviso: Duo.naranja
        case .fallo: Duo.rojo
        case .info: Duo.azul
        }
    }
    var oscuro: Color {
        switch self {
        case .acierto: Duo.verdeOscuro
        case .aviso: Duo.naranjaOscuro
        case .fallo: Duo.rojoOscuro
        case .info: Duo.azulOscuro
        }
    }
    func fondo(_ esquema: ColorScheme) -> Color {
        if esquema == .dark { return principal.opacity(0.18) }
        switch self {
        case .acierto: return Duo.verdeFondo
        case .aviso: return Duo.naranjaFondo
        case .fallo: return Duo.rojoFondo
        case .info: return Duo.azulFondo
        }
    }
    func texto(_ esquema: ColorScheme) -> Color { esquema == .dark ? principal : oscuro }
    var icono: String {
        switch self {
        case .acierto: "checkmark"
        case .aviso: "exclamationmark"
        case .fallo: "xmark"
        case .info: "lightbulb.fill"
        }
    }
}

/// Panel de corrección: icono redondo, título grande, contenido y botones.
struct BannerDuo<Contenido: View, Botones: View>: View {
    let tono: TonoDuo
    let titulo: String
    @ViewBuilder var contenido: () -> Contenido
    @ViewBuilder var botones: () -> Botones
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(esquema == .dark ? tono.principal : .white)
                    Image(systemName: tono.icono)
                        .font(.system(size: 18, weight: .black))
                        .foregroundStyle(esquema == .dark ? .white : tono.principal)
                }
                .frame(width: 38, height: 38)
                Text(titulo)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundStyle(tono.texto(esquema))
            }
            contenido()
            botones()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(tono.fondo(esquema)))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Encabezado pequeño en mayúsculas («AMENAZA DEL RIVAL»).
struct EtiquetaDuo: View {
    let texto: String
    var color: Color = .secondary
    var body: some View {
        Text(texto.uppercased())
            .font(.system(.caption, design: .rounded).weight(.heavy))
            .tracking(0.8)
            .foregroundStyle(color)
    }
}

/// Una jugada en una ficha: la pieza dibujada y la notación en grande.
struct FichaJugada: View {
    let san: String
    var pieza: Piece? = nil
    var color: Color = Duo.gris
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        HStack(spacing: 6) {
            if let pieza { PiezaView(pieza: pieza, tamano: 38, segunAjuste: false).frame(width: 34, height: 34) }
            Figuras.texto(san, .title3)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(.primary)
        }
        .padding(.leading, pieza == nil ? 14 : 8)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(esquema == .dark ? Color(white: 0.42) : .white))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color, lineWidth: 2))
        .background(RoundedRectangle(cornerRadius: 12).fill(color).offset(y: 3))
        .padding(.bottom, 3)
    }
}

/// Fila «etiqueta + fichas».
struct FilaFichas: View {
    let etiqueta: String
    let fichas: [(san: String, pieza: Piece?)]
    let color: Color
    var etiquetaColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            EtiquetaDuo(texto: etiqueta, color: etiquetaColor)
            HStack(spacing: 10) {
                ForEach(Array(fichas.enumerated()), id: \.offset) { _, f in
                    FichaJugada(san: f.san, pieza: f.pieza, color: color)
                }
            }
        }
    }
}

/// Botón grueso con relieve que se hunde al pulsarlo.
struct BotonDuo: ButtonStyle {
    var relleno: Color
    var sombra: Color
    var texto: Color = .white
    var borde: Color? = nil

    static func principal(_ t: TonoDuo) -> BotonDuo { BotonDuo(relleno: t.principal, sombra: t.oscuro) }
    static func secundario(_ esquema: ColorScheme, texto: Color = Duo.azul) -> BotonDuo {
        BotonDuo(relleno: esquema == .dark ? Color(white: 0.13) : .white,
                 sombra: esquema == .dark ? Color(white: 0.3) : Duo.gris,
                 texto: texto,
                 borde: esquema == .dark ? Color(white: 0.3) : Duo.gris)
    }

    func makeBody(configuration: Configuration) -> some View {
        Cuerpo(configuration: configuration, estilo: self)
    }

    private struct Cuerpo: View {
        let configuration: Configuration
        let estilo: BotonDuo
        @Environment(\.isEnabled) private var activo
        @Environment(\.isFocused) private var enfocado

        var body: some View {
            let pulsado = configuration.isPressed
            let relleno = activo ? estilo.relleno : Duo.gris
            let sombra = activo ? estilo.sombra : Duo.grisOscuro
            configuration.label
                .font(.system(.body, design: .rounded).weight(.heavy))
                .textCase(.uppercase)
                .tracking(0.6)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(activo ? estilo.texto : Duo.grisOscuro)
                .padding(.vertical, 13)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 14).fill(relleno))
                .overlay {
                    if let b = estilo.borde { RoundedRectangle(cornerRadius: 14).strokeBorder(b, lineWidth: 2) }
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(sombra).offset(y: pulsado ? 0 : 4))
                .offset(y: pulsado ? 4 : 0)
                .padding(.bottom, 4)
                #if os(tvOS)
                // En el Apple TV el botón con el foco tiene que verse a distancia:
                // borde blanco grueso, más grande y con sombra.
                .overlay {
                    if enfocado {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(Color.white, lineWidth: 6)
                            .padding(-5)
                    }
                }
                .shadow(color: .black.opacity(enfocado ? 0.6 : 0), radius: 16, y: 8)
                .scaleEffect(enfocado ? 1.07 : 1)
                .animation(.easeOut(duration: 0.15), value: enfocado)
                #endif
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.08), value: pulsado)
        }
    }
}

extension EstadoTablero {
    /// Notación en español de una jugada desde esta posición.
    func sanMostrar(_ uci: String) -> String {
        san(de: uci).map { Notacion.mostrar($0) } ?? uci
    }

    /// La pieza que hace la jugada.
    func piezaQueMueve(_ uci: String) -> Piece? {
        UCI.partes(uci).flatMap { pieza(en: $0.desde) }
    }

    func ficha(_ uci: String) -> (san: String, pieza: Piece?) { (sanMostrar(uci), piezaQueMueve(uci)) }
}
