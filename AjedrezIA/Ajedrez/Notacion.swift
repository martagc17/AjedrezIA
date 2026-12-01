import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import ChessKit

/// Cómo se muestran las jugadas: letras españolas (Cf3), inglesas (Nf3) o figuras (♘f3).
enum EstiloNotacion: String, CaseIterable, Identifiable {
    case espanola, inglesa, figuras
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .espanola: String(localized: "Letras del idioma") + " (" + Notacion.mostrar("Nf3", estilo: .espanola) + ")"
        case .inglesa: String(localized: "Letras inglesas (Nf3)")
        case .figuras: String(localized: "Figuras (♘f3)")
        }
    }

    static let clave = "notacion.estilo"
    static var actual: EstiloNotacion {
        EstiloNotacion(rawValue: UserDefaults.standard.string(forKey: clave) ?? "") ?? .espanola
    }
}

enum Notacion {
    /// Idioma en el que se está mostrando la app («es», «fr», «zh»…).
    static var idioma: String {
        let l = Bundle.main.preferredLocalizations.first ?? "es"
        return String(l.prefix(2))
    }

    /// Letras de las piezas en el idioma de la app (nil = las inglesas, que son las habituales
    /// en japonés, coreano, chino, árabe e hindi).
    static var letrasLocales: [Character: String]? {
        switch idioma {
        case "es", "it": ["K": "R", "Q": "D", "R": "T", "B": "A", "N": "C"]
        case "fr": ["K": "R", "Q": "D", "R": "T", "B": "F", "N": "C"]
        case "de": ["K": "K", "Q": "D", "R": "T", "B": "L", "N": "S"]
        case "pt": ["K": "R", "Q": "D", "R": "T", "B": "B", "N": "C"]
        case "ru": ["K": "Кр", "Q": "Ф", "R": "Л", "B": "С", "N": "К"]
        case "tr": ["K": "Ş", "Q": "V", "R": "K", "B": "F", "N": "A"]
        default: nil
        }
    }

    static let letrasFiguras: [Character: String] = ["K": "♔", "Q": "♕", "R": "♖", "B": "♗", "N": "♘"]

    /// Convierte un SAN (con letras inglesas) al estilo elegido.
    static func mostrar(_ san: String, estilo: EstiloNotacion = .actual) -> String {
        let tabla: [Character: String]
        switch estilo {
        case .inglesa: return san
        case .espanola: guard let t = letrasLocales else { return san }; tabla = t
        case .figuras: tabla = letrasFiguras
        }
        var r = ""
        for ch in san {
            if let s = tabla[ch] { r += s } else { r.append(ch) }
        }
        return r
    }

    /// Tamaño de las figuras en la lista: un 15 % menos que el estilo «title3» del sistema.
    static var tamanoFigura: CGFloat {
        #if os(macOS)
        NSFont.preferredFont(forTextStyle: .title3).pointSize * 0.85
        #else
        UIFont.preferredFont(forTextStyle: .title3).pointSize * 0.85
        #endif
    }

    static func linea(_ sanes: [String], fen: String, estilo: EstiloNotacion = .actual) -> String {
        mostrar(Partida.textoJugadas(sanes, fen: fen), estilo: estilo)
    }

    /// Para textos escritos a mano (lecciones), que llevan las jugadas en SAN inglés («Nf3»):
    /// las pasa al estilo elegido («Cf3», «Nf3» o «♘f3»).
    static func jugadasEnTexto(_ texto: String, estilo: EstiloNotacion = .actual) -> String {
        guard estilo != .inglesa,
              let re = try? NSRegularExpression(pattern: "(?<![A-Za-zÀ-ÿ0-9])([KQRBN])(?=[a-h]?[1-8]?x?[a-h][1-8](?![0-9A-Za-z]))")
        else { return texto }
        let ns = texto as NSString
        var r = ""
        var ultimo = 0
        for m in re.matches(in: texto, range: NSRange(location: 0, length: ns.length)) {
            r += ns.substring(with: NSRange(location: ultimo, length: m.range.location - ultimo))
            r += mostrar(ns.substring(with: m.range), estilo: estilo)
            ultimo = m.range.location + m.range.length
        }
        return r + ns.substring(from: ultimo)
    }

    /// Texto de una jugada para la IA: «Cf3 (g1f3)».
    static func paraIA(_ san: String, uci: String) -> String { "\(san) (\(uci))" }
}

/// Glifos Unicode de las piezas (con selector de texto para que no salgan como emoji).
enum Glifos {
    static func relleno(_ k: Piece.Kind) -> String {
        let g: String
        switch k {
        case .king: g = "\u{265A}"
        case .queen: g = "\u{265B}"
        case .rook: g = "\u{265C}"
        case .bishop: g = "\u{265D}"
        case .knight: g = "\u{265E}"
        case .pawn: g = "\u{265F}"
        }
        return g + "\u{FE0E}"
    }

    static func contorno(_ k: Piece.Kind) -> String {
        let g: String
        switch k {
        case .king: g = "\u{2654}"
        case .queen: g = "\u{2655}"
        case .rook: g = "\u{2656}"
        case .bishop: g = "\u{2657}"
        case .knight: g = "\u{2658}"
        case .pawn: g = "\u{2659}"
        }
        return g + "\u{FE0E}"
    }
}

/// Texto con las figuras Unicode (♔♕♖♗♘, y también ♚♛♜♝♞ si las escribe la IA) cambiadas por
/// los dibujos de las piezas ChatGPT (`Assets.xcassets/Figuras`), del alto del texto.
/// Se usa en todo lo que enseña jugadas: chat del profesor, fichas, aperturas, mensajes…
@MainActor
enum Figuras {
    private static func letra(_ ch: Character) -> Character? {
        guard let u = ch.unicodeScalars.first else { return nil }
        switch u.value {
        case 0x2654, 0x265A: return "K"
        case 0x2655, 0x265B: return "Q"
        case 0x2656, 0x265C: return "R"
        case 0x2657, 0x265D: return "B"
        case 0x2658, 0x265E: return "N"
        default: return nil
        }
    }

    /// Tamaño en puntos del estilo de texto del sistema.
    static func puntos(_ estilo: Font.TextStyle) -> CGFloat {
        #if os(macOS)
        let e: NSFont.TextStyle
        #else
        let e: UIFont.TextStyle
        #endif
        switch estilo {
        case .largeTitle:
            #if os(tvOS)
            e = .title1
            #else
            e = .largeTitle
            #endif
        case .title: e = .title1
        case .title2: e = .title2
        case .title3: e = .title3
        case .headline: e = .headline
        case .subheadline: e = .subheadline
        case .callout: e = .callout
        case .footnote: e = .footnote
        case .caption: e = .caption1
        case .caption2: e = .caption2
        default: e = .body
        }
        #if os(macOS)
        return NSFont.preferredFont(forTextStyle: e).pointSize
        #else
        return UIFont.preferredFont(forTextStyle: e).pointSize
        #endif
    }

    private static var cache: [String: Image] = [:]

    /// Dibujo de la figura con el alto pedido (las imágenes dentro de un `Text` no se pueden
    /// escalar, así que se prepara ya del tamaño justo).
    static func imagen(_ letra: Character, alto: CGFloat) -> Image {
        let clave = "\(letra)-\(Int(alto * 10))"
        if let i = cache[clave] { return i }
        let nombre = "figura_\(letra)"
        #if os(macOS)
        guard let base = NSImage(named: nombre), base.size.height > 0 else { return Image(systemName: "questionmark") }
        let tam = NSSize(width: alto * base.size.width / base.size.height, height: alto)
        let nueva = NSImage(size: tam, flipped: false) { r in base.draw(in: r); return true }
        let i = Image(nsImage: nueva).renderingMode(.original)
        #else
        guard let base = UIImage(named: nombre), base.size.height > 0 else { return Image(systemName: "questionmark") }
        let tam = CGSize(width: alto * base.size.width / base.size.height, height: alto)
        let nueva = UIGraphicsImageRenderer(size: tam).image { _ in base.draw(in: CGRect(origin: .zero, size: tam)) }
        let i = Image(uiImage: nueva).renderingMode(.original)
        #endif
        cache[clave] = i
        return i
    }

    static func texto(_ s: String, _ estilo: Font.TextStyle = .body) -> Text {
        texto(AttributedString(s), estilo)
    }

    static func texto(_ s: AttributedString, _ estilo: Font.TextStyle = .body) -> Text {
        guard s.characters.contains(where: { letra($0) != nil }) else { return Text(s) }
        let pt = puntos(estilo)
        let alto = pt * 1.2
        var t = Text(verbatim: "")
        var inicio = s.startIndex
        var i = s.startIndex
        while i < s.endIndex {
            let sig = s.characters.index(after: i)
            if let l = letra(s.characters[i]) {
                if inicio < i { t = Text("\(t)\(Text(AttributedString(s[inicio..<i])))") }
                let figura = Text(imagen(l, alto: alto)).baselineOffset(-pt * 0.22)
                // U+2060 (unión de palabras) para que la línea no se parta entre la figura y la casilla.
                t = Text("\(t)\(figura)\(Text(verbatim: "\u{2060}"))")
                inicio = sig
            }
            i = sig
        }
        if inicio < s.endIndex { t = Text("\(t)\(Text(AttributedString(s[inicio..<s.endIndex])))") }
        return t
    }
}

/// Una jugada en la lista. Con la notación de figuras, cada figura es el dibujo de la pieza
/// (juego «ChatGPT», con el contorno engordado: `herramientas/figuras_notacion.py`).
struct JugadaTexto: View {
    let san: String
    @AppStorage(EstiloNotacion.clave) private var estilo = EstiloNotacion.espanola.rawValue

    private struct Trozo: Identifiable {
        let id: Int
        let figura: Character?
        let texto: String
    }

    private var trozos: [Trozo] {
        var r: [Trozo] = []
        var tramo = ""
        for ch in san {
            if "KQRBN".contains(ch) {
                if !tramo.isEmpty { r.append(Trozo(id: r.count, figura: nil, texto: tramo)); tramo = "" }
                r.append(Trozo(id: r.count, figura: ch, texto: ""))
            } else {
                tramo.append(ch)
            }
        }
        if !tramo.isEmpty { r.append(Trozo(id: r.count, figura: nil, texto: tramo)) }
        return r
    }

    var body: some View {
        if EstiloNotacion(rawValue: estilo) == .figuras {
            HStack(alignment: .center, spacing: 1) {
                ForEach(trozos) { t in
                    if let f = t.figura {
                        Image("figura_\(f)")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(height: Notacion.tamanoFigura * 1.1)
                    } else {
                        Text(verbatim: t.texto)
                    }
                }
            }
        } else {
            Text(verbatim: Notacion.mostrar(san, estilo: EstiloNotacion(rawValue: estilo) ?? .espanola))
        }
    }
}
