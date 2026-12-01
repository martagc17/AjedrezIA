import Foundation
import ChessKit

let fenEstandar = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

/// Jugadas en notación UCI («e2e4», «e7e8q»), que es la que usa Stockfish.
enum UCI {
    static func casilla<S: StringProtocol>(_ s: S) -> Square? {
        guard s.count == 2, let f = s.first, let r = s.last,
              "abcdefgh".contains(f), let n = Int(String(r)), (1...8).contains(n) else { return nil }
        return Square(String(s))
    }

    static func partes(_ uci: String) -> (desde: Square, hasta: Square, corona: Piece.Kind?)? {
        guard uci.count == 4 || uci.count == 5 else { return nil }
        guard let d = casilla(uci.prefix(2)), let h = casilla(uci.dropFirst(2).prefix(2)) else { return nil }
        var k: Piece.Kind?
        if uci.count == 5 {
            switch uci.last! {
            case "q": k = .queen
            case "r": k = .rook
            case "b": k = .bishop
            case "n": k = .knight
            default: return nil
            }
        }
        return (d, h, k)
    }

    static func texto(_ d: Square, _ h: Square, _ k: Piece.Kind? = nil) -> String {
        var s = d.notation + h.notation
        switch k {
        case .queen: s += "q"
        case .rook: s += "r"
        case .bishop: s += "b"
        case .knight: s += "n"
        default: break
        }
        return s
    }
}

/// Una posición con sus reglas (envuelve el `Board` de ChessKit).
struct EstadoTablero {
    private(set) var board: Board

    init(fen: String = fenEstandar) {
        board = Board(position: Position(fen: fen) ?? .standard)
    }

    var fen: String { board.position.fen }
    var turno: Piece.Color { board.position.sideToMove }
    var piezas: [Piece] { board.position.pieces }

    func pieza(en c: Square) -> Piece? { board.position.piece(at: c) }

    /// Casillas a las que puede ir la pieza (solo si le toca mover).
    func destinos(desde c: Square) -> [Square] {
        guard let p = pieza(en: c), p.color == turno else { return [] }
        return board.legalMoves(forPieceAt: c)
    }

    func esPromocion(desde d: Square, hasta h: Square) -> Bool {
        guard let p = pieza(en: d), p.kind == .pawn else { return false }
        return (p.color == .white && h.rank.value == 8) || (p.color == .black && h.rank.value == 1)
    }

    func esLegal(_ uci: String) -> Bool {
        guard let (d, h, _) = UCI.partes(uci) else { return false }
        return destinos(desde: d).contains(h)
    }

    /// Hace la jugada si es legal y devuelve el movimiento (con su SAN).
    @discardableResult
    mutating func jugar(_ uci: String) -> Move? {
        guard let (d, h, k) = UCI.partes(uci), esLegal(uci) else { return nil }
        guard let m = board.move(pieceAt: d, to: h) else { return nil }
        if case .promotion(let pm) = board.state {
            return board.completePromotion(of: pm, to: k ?? .queen)
        }
        return m
    }

    /// Todas las jugadas legales en UCI (las coronaciones, con las cuatro piezas).
    var jugadasLegales: [String] {
        var r: [String] = []
        for p in piezas where p.color == turno {
            for h in board.legalMoves(forPieceAt: p.square) {
                if esPromocion(desde: p.square, hasta: h) {
                    for k in [Piece.Kind.queen, .rook, .bishop, .knight] { r.append(UCI.texto(p.square, h, k)) }
                } else {
                    r.append(UCI.texto(p.square, h))
                }
            }
        }
        return r
    }

    func san(de uci: String) -> String? {
        var copia = self
        return copia.jugar(uci)?.san
    }

    /// Convierte una línea UCI en SAN a partir de esta posición.
    func sanes(de linea: [String]) -> [String] {
        var copia = self
        var r: [String] = []
        for u in linea {
            guard let m = copia.jugar(u) else { break }
            r.append(m.san)
        }
        return r
    }

    /// Busca la jugada UCI que corresponde a un SAN.
    func uci(deSAN san: String) -> String? {
        let limpio = san.trimmingCharacters(in: CharacterSet(charactersIn: "!?+# "))
        for u in jugadasLegales {
            if let s = self.san(de: u), s.trimmingCharacters(in: CharacterSet(charactersIn: "+#")) == limpio { return u }
        }
        return nil
    }

    var estado: Board.State { board.state }

    var enJaque: Bool {
        if case .check = board.state { return true }
        if case .checkmate = board.state { return true }
        return false
    }

    var casillaRey: Square? {
        piezas.first { $0.kind == .king && $0.color == turno }?.square
    }

    var terminada: Bool { resultado != nil }

    /// "1-0", "0-1", "1/2-1/2" o nil si sigue.
    var resultado: String? {
        switch board.state {
        case .checkmate(let color): return color == .white ? "0-1" : "1-0"
        case .draw: return "1/2-1/2"
        default: return nil
        }
    }

    var descripcionFinal: String? {
        switch board.state {
        case .checkmate(let color): return color == .white ? String(localized: "Jaque mate. Ganan las negras.") : String(localized: "Jaque mate. Ganan las blancas.")
        case .draw(let motivo):
            switch motivo {
            case .stalemate: return String(localized: "Tablas por rey ahogado.")
            case .insufficientMaterial: return String(localized: "Tablas por material insuficiente.")
            case .repetition: return String(localized: "Tablas por triple repetición.")
            case .fiftyMoves: return String(localized: "Tablas por la regla de las 50 jugadas.")
            case .agreement: return String(localized: "Tablas de mutuo acuerdo.")
            }
        default: return nil
        }
    }

    /// Material (peón 1, caballo/alfil 3, torre 5, dama 9) de cada bando.
    func material(_ color: Piece.Color) -> Int {
        piezas.filter { $0.color == color }.reduce(0) { $0 + $1.kind.valor }
    }

    // MARK: Ataques (para explicar el mate y el ahogado)

    private static let dirsTorre = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let dirsAlfil = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    private static func casilla(_ f: Int, _ r: Int) -> Square? {
        guard (1...8).contains(f), (1...8).contains(r) else { return nil }
        return Square("\(Square.File.allCases[f - 1].rawValue)\(r)")
    }

    /// Casillas que ataca la pieza `p`. La casilla `ignorando` se trata como vacía
    /// (sirve para ver qué casillas siguen atacadas si el rey se aparta).
    func ataques(de p: Piece, ignorando ignorar: Square? = nil) -> [Square] {
        let f = p.square.file.number, r = p.square.rank.value
        var res: [Square] = []
        func rayos(_ dirs: [(Int, Int)]) {
            for (df, dr) in dirs {
                var ff = f + df, rr = r + dr
                while let s = Self.casilla(ff, rr) {
                    res.append(s)
                    if s != ignorar, pieza(en: s) != nil { break }
                    ff += df; rr += dr
                }
            }
        }
        func saltos(_ d: [(Int, Int)]) {
            for (df, dr) in d { if let s = Self.casilla(f + df, r + dr) { res.append(s) } }
        }
        switch p.kind {
        case .pawn: let dir = p.color == .white ? 1 : -1; saltos([(-1, dir), (1, dir)])
        case .knight: saltos([(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)])
        case .bishop: rayos(Self.dirsAlfil)
        case .rook: rayos(Self.dirsTorre)
        case .queen: rayos(Self.dirsAlfil + Self.dirsTorre)
        case .king: saltos(Self.dirsAlfil + Self.dirsTorre)
        }
        return res
    }

    /// Piezas de `color` que atacan la casilla `s`.
    func atacantes(de s: Square, por color: Piece.Color, ignorando: Square? = nil) -> [Piece] {
        piezas.filter { $0.color == color && $0.square != ignorando && ataques(de: $0, ignorando: ignorando).contains(s) }
    }

    struct ExplicacionFinal {
        var esMate: Bool
        var rey: Square
        /// Piezas que dan jaque (ninguna en el ahogado).
        var atacantes: [Piece]
        /// Casillas a las que el rey no puede ir porque están atacadas.
        var atacadas: [Square]
        /// Casillas a las que el rey no puede ir porque las ocupan sus propias piezas.
        var ocupadas: [Square]
        var texto: String
    }

    /// Por qué la partida ha acabado en mate o en rey ahogado (nil en cualquier otro caso).
    var explicacionFinal: ExplicacionFinal? {
        let esMate: Bool
        switch board.state {
        case .checkmate: esMate = true
        case .draw(let motivo):
            guard case .stalemate = motivo else { return nil }
            esMate = false
        default: return nil
        }
        guard let rey = casillaRey else { return nil }
        let bando = turno
        let rival: Piece.Color = bando == .white ? .black : .white
        let dan = esMate ? atacantes(de: rey, por: rival) : []
        var atacadas: [Square] = [], ocupadas: [Square] = []
        let f = rey.file.number, r = rey.rank.value
        for (df, dr) in Self.dirsAlfil + Self.dirsTorre {
            guard let s = Self.casilla(f + df, r + dr) else { continue }
            if pieza(en: s)?.color == bando { ocupadas.append(s); continue }
            if !atacantes(de: s, por: rival, ignorando: rey).isEmpty { atacadas.append(s) }
        }

        // Frases enteras (no trozos pegados) para que se puedan traducir.
        var partes: [String] = []
        var motivos: [String] = []
        if !atacadas.isEmpty {
            motivos.append(atacadas.count == 1 ? String(localized: "La casilla marcada con ✕ está atacada.")
                                               : String(localized: "Las \(atacadas.count) casillas marcadas con ✕ están atacadas."))
        }
        if !ocupadas.isEmpty {
            if atacadas.isEmpty {
                motivos.append(ocupadas.count == 1 ? String(localized: "Su única casilla la ocupa una pieza suya.")
                                                   : String(localized: "Todas sus casillas las ocupan sus propias piezas."))
            } else {
                motivos.append(ocupadas.count == 1 ? String(localized: "Otra la ocupa una pieza suya.")
                                                   : String(localized: "Otras \(ocupadas.count) las ocupan sus propias piezas."))
            }
        }
        if esMate {
            if dan.count == 1, let a = dan.first {
                partes.append(a.kind.daJaque(desde: a.square.notation))
                partes.append(String(localized: "El rey no puede escapar."))
                partes += motivos
                let pegado = abs(a.square.file.number - f) <= 1 && abs(a.square.rank.value - r) <= 1
                let interponer = [.bishop, .rook, .queen].contains(a.kind) && !pegado
                partes.append(interponer ? String(localized: "Y ninguna pieza puede capturar a la que da jaque ni ponerse en medio.")
                                         : String(localized: "Y ninguna pieza puede capturar a la que da jaque."))
            } else {
                partes.append(String(localized: "Jaque doble: dos piezas atacan a la vez al rey (flechas rojas)."))
                partes.append(String(localized: "Contra un jaque doble solo vale mover el rey, y no puede."))
                partes += motivos
            }
        } else {
            partes.append(bando == .white
                ? String(localized: "Les toca a las blancas y no tienen ninguna jugada legal, pero su rey no está en jaque: es rey ahogado y son tablas.")
                : String(localized: "Les toca a las negras y no tienen ninguna jugada legal, pero su rey no está en jaque: es rey ahogado y son tablas."))
            partes.append(String(localized: "El rey no puede moverse."))
            partes += motivos
            if piezas.contains(where: { $0.color == bando && $0.kind != .king }) {
                partes.append(String(localized: "Y sus otras piezas están bloqueadas o clavadas."))
            }
        }
        return ExplicacionFinal(esMate: esMate, rey: rey, atacantes: dan, atacadas: atacadas, ocupadas: ocupadas,
                                texto: partes.joined(separator: " "))
    }

    /// Dibujo de texto del tablero para dárselo a la IA.
    var dibujo: String {
        var filas: [String] = []
        for r in stride(from: 8, through: 1, by: -1) {
            var f = "\(r) "
            for c in Square.File.allCases {
                if let p = pieza(en: Square("\(c.rawValue)\(r)")) { f += p.letraFEN + " " } else { f += ". " }
            }
            filas.append(f)
        }
        filas.append("  a b c d e f g h")
        return filas.joined(separator: "\n")
    }
}

extension Piece.Kind {
    var valor: Int {
        switch self {
        case .pawn: 1
        case .knight, .bishop: 3
        case .rook: 5
        case .queen: 9
        case .king: 0
        }
    }

    var nombre: String {
        switch self {
        case .pawn: "peón"
        case .knight: "caballo"
        case .bishop: "alfil"
        case .rook: "torre"
        case .queen: "dama"
        case .king: "rey"
        }
    }

    /// Nombre para mostrar (traducido). `nombre` se queda en español para la IA.
    var nombreLocal: String {
        switch self {
        case .pawn: String(localized: "peón")
        case .knight: String(localized: "caballo")
        case .bishop: String(localized: "alfil")
        case .rook: String(localized: "torre")
        case .queen: String(localized: "dama")
        case .king: String(localized: "rey")
        }
    }

    /// «El caballo de e5 da jaque al rey (flecha roja).»
    func daJaque(desde c: String) -> String {
        switch self {
        case .pawn: String(localized: "El peón de \(c) da jaque al rey (flecha roja).")
        case .knight: String(localized: "El caballo de \(c) da jaque al rey (flecha roja).")
        case .bishop: String(localized: "El alfil de \(c) da jaque al rey (flecha roja).")
        case .rook: String(localized: "La torre de \(c) da jaque al rey (flecha roja).")
        case .queen: String(localized: "La dama de \(c) da jaque al rey (flecha roja).")
        case .king: String(localized: "El rey de \(c) da jaque al rey (flecha roja).")
        }
    }

    /// «la dama», «el caballo»…
    var conArticulo: String {
        switch self {
        case .rook, .queen: "la \(nombre)"
        default: "el \(nombre)"
        }
    }

    /// «a la dama», «al caballo»…
    var conArticuloA: String {
        switch self {
        case .rook, .queen: "a la \(nombre)"
        default: "al \(nombre)"
        }
    }
}

extension String {
    var capitalizadaPrimera: String { prefix(1).uppercased() + dropFirst() }
}

extension Piece {
    var letraFEN: String {
        let l: String
        switch kind {
        case .pawn: l = "p"
        case .knight: l = "n"
        case .bishop: l = "b"
        case .rook: l = "r"
        case .queen: l = "q"
        case .king: l = "k"
        }
        return color == .white ? l.uppercased() : l
    }
}

extension Piece.Color {
    var nombre: String { self == .white ? "blancas" : "negras" }   // para la IA
    var nombreLocal: String { self == .white ? String(localized: "Blancas") : String(localized: "Negras") }
    var juegasCon: String { self == .white ? String(localized: "Juegas con las blancas") : String(localized: "Juegas con las negras") }
    var juegan: String { self == .white ? String(localized: "Juegan las blancas.") : String(localized: "Juegan las negras.") }
}

/// Una partida: posición de partida y jugadas en UCI. Se guarda y se envía por Game Center tal cual.
struct Partida: Codable, Equatable {
    var fenInicial: String = fenEstandar
    var jugadas: [String] = []
    var blancas: String = String(localized: "Blancas")
    var negras: String = String(localized: "Negras")
    var resultadoForzado: String?    // abandono, tiempo o tablas acordadas
    var fecha: Date = .now

    /// Posición después de `n` jugadas (todas si es nil).
    func tablero(tras n: Int? = nil) -> EstadoTablero {
        var t = EstadoTablero(fen: fenInicial)
        for u in jugadas.prefix(n ?? jugadas.count) { t.jugar(u) }
        return t
    }

    var sanes: [String] { EstadoTablero(fen: fenInicial).sanes(de: jugadas) }

    var resultado: String? { resultadoForzado ?? tablero().resultado }

    /// PGN con cabeceras básicas.
    var pgn: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        var s = "[Event \"Ajedrez IA\"]\n[Date \"\(f.string(from: fecha))\"]\n[White \"\(blancas)\"]\n[Black \"\(negras)\"]\n[Result \"\(resultado ?? "*")\"]\n"
        if fenInicial != fenEstandar { s += "[SetUp \"1\"]\n[FEN \"\(fenInicial)\"]\n" }
        s += "\n" + Partida.textoJugadas(sanes, fen: fenInicial) + " " + (resultado ?? "*")
        return s
    }

    static func textoJugadas(_ sanes: [String], fen: String) -> String {
        let negrasEmpiezan = fen.split(separator: " ").dropFirst().first == "b"
        let numInicial = Int(fen.split(separator: " ").last ?? "1") ?? 1
        var r: [String] = []
        for (i, s) in sanes.enumerated() {
            let ply = i + (negrasEmpiezan ? 1 : 0)
            let num = numInicial + ply / 2
            if ply % 2 == 0 { r.append("\(num). \(s)") }
            else if i == 0 { r.append("\(num)... \(s)") }
            else { r.append(s) }
        }
        return r.joined(separator: " ")
    }

    /// Lee un PGN (o una lista de jugadas en SAN) con el analizador propio.
    static func desdePGN(_ texto: String) -> Partida? {
        var p = Partida()
        var cuerpo = ""
        for linea in texto.components(separatedBy: .newlines) {
            let l = linea.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") {
                if let v = valorCabecera(l, "FEN") { p.fenInicial = v }
                if let v = valorCabecera(l, "White") { p.blancas = v }
                if let v = valorCabecera(l, "Black") { p.negras = v }
            } else {
                cuerpo += " " + l
            }
        }
        // Quita comentarios {…}, variantes (…) y NAG $n.
        var limpio = ""
        var llaves = 0, parentesis = 0
        for ch in cuerpo {
            if ch == "{" { llaves += 1; continue }
            if ch == "}" { llaves = max(0, llaves - 1); continue }
            if llaves > 0 { continue }
            if ch == "(" { parentesis += 1; continue }
            if ch == ")" { parentesis = max(0, parentesis - 1); continue }
            if parentesis > 0 { continue }
            limpio.append(ch)
        }
        var t = EstadoTablero(fen: p.fenInicial)
        for token in limpio.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
            var tk = String(token)
            if ["1-0", "0-1", "1/2-1/2", "*"].contains(tk) { break }
            if tk.hasPrefix("$") { continue }
            if let punto = tk.lastIndex(of: ".") { tk = String(tk[tk.index(after: punto)...]) }
            if tk.isEmpty { continue }
            tk = tk.replacingOccurrences(of: "0-0-0", with: "O-O-O").replacingOccurrences(of: "0-0", with: "O-O")
            let u: String? = t.esLegal(tk) ? tk : t.uci(deSAN: tk)
            guard let u, t.jugar(u) != nil else { return p.jugadas.isEmpty ? nil : p }
            p.jugadas.append(u)
        }
        return p.jugadas.isEmpty ? nil : p
    }

    private static func valorCabecera(_ l: String, _ nombre: String) -> String? {
        guard l.hasPrefix("[\(nombre) \"") else { return nil }
        let resto = l.dropFirst(nombre.count + 3)
        guard let fin = resto.firstIndex(of: "\"") else { return nil }
        return String(resto[..<fin])
    }
}
