import Foundation
import Observation

// MARK: - Problemas (base de Lichess, dominio público)

struct Problema: Codable, Identifiable, Hashable {
    let id: String
    let fen: String
    let m: String       // jugadas UCI: la primera es del rival, luego alternan alumno/rival
    let r: Int          // valoración
    let t: String       // temas separados por espacios

    var jugadas: [String] { m.split(separator: " ").map(String.init) }
    var temas: [String] { t.split(separator: " ").map(String.init) }
    var temasEnEspanol: [String] { temas.compactMap { Temas.nombres[$0] } }
}

enum Temas {
    static let nombres: [String: String] = [
        "mate": String(localized: "Mate"), "mateIn1": String(localized: "Mate en 1"), "mateIn2": String(localized: "Mate en 2"), "mateIn3": String(localized: "Mate en 3"),
        "mateIn4": String(localized: "Mate en 4"), "mateIn5": String(localized: "Mate en 5 o más"), "fork": String(localized: "Ataque doble (horquilla)"),
        "pin": String(localized: "Clavada"), "skewer": String(localized: "Enfilada"), "discoveredAttack": String(localized: "Ataque a la descubierta"),
        "doubleCheck": String(localized: "Jaque doble"), "sacrifice": String(localized: "Sacrificio"), "deflection": String(localized: "Desviación"),
        "attraction": String(localized: "Atracción"), "decoy": String(localized: "Señuelo"), "hangingPiece": String(localized: "Pieza indefensa"),
        "trappedPiece": String(localized: "Pieza atrapada"), "backRankMate": String(localized: "Mate del pasillo"),
        "smotheredMate": String(localized: "Mate de la coz"), "promotion": String(localized: "Coronación"), "underPromotion": String(localized: "Subpromoción"),
        "advancedPawn": String(localized: "Peón avanzado"), "endgame": String(localized: "Final"), "middlegame": String(localized: "Medio juego"),
        "opening": String(localized: "Apertura"), "short": String(localized: "Corto"), "long": String(localized: "Largo"), "veryLong": String(localized: "Muy largo"),
        "oneMove": String(localized: "Una jugada"), "crushing": String(localized: "Ventaja decisiva"), "advantage": String(localized: "Ventaja"),
        "equality": String(localized: "Igualar"), "defensiveMove": String(localized: "Jugada defensiva"), "quietMove": String(localized: "Jugada tranquila"),
        "zugzwang": String(localized: "Zugzwang"), "xRayAttack": String(localized: "Rayos X"), "interference": String(localized: "Interferencia"),
        "intermezzo": String(localized: "Jugada intermedia"), "clearance": String(localized: "Despeje"), "capturingDefender": String(localized: "Eliminar al defensor"),
        "exposedKing": String(localized: "Rey expuesto"), "kingsideAttack": String(localized: "Ataque en el flanco de rey"),
        "queensideAttack": String(localized: "Ataque en el flanco de dama"), "rookEndgame": String(localized: "Final de torres"),
        "pawnEndgame": String(localized: "Final de peones"), "queenEndgame": String(localized: "Final de damas"), "bishopEndgame": String(localized: "Final de alfiles"),
        "knightEndgame": String(localized: "Final de caballos"), "queenRookEndgame": String(localized: "Final de dama y torre"),
        "enPassant": String(localized: "Captura al paso"), "castling": String(localized: "Enroque"), "arabianMate": String(localized: "Mate árabe"),
        "anastasiaMate": String(localized: "Mate de Anastasia"), "bodenMate": String(localized: "Mate de Boden"), "hookMate": String(localized: "Mate del gancho"),
        "dovetailMate": String(localized: "Mate de la cola de milano"), "doubleBishopMate": String(localized: "Mate de los dos alfiles"),
        "killBoxMate": String(localized: "Mate en caja"), "vukovicMate": String(localized: "Mate de Vukovic"), "balestraMate": String(localized: "Mate de Balestra"),
        "blindSwineMate": String(localized: "Mate de los cerdos ciegos"), "cornerMate": String(localized: "Mate en la esquina"),
        "triangleMate": String(localized: "Mate del triángulo"), "epauletteMate": String(localized: "Mate de las charreteras"),
        "masterVsAmateur": String(localized: "Maestro contra aficionado"), "master": String(localized: "Partida de maestros"), "superGM": String(localized: "Partida de supergrandes"),
    ]

    /// Temas que se ofrecen como filtro.
    static let filtros = ["mateIn1", "mateIn2", "mateIn3", "fork", "pin", "skewer", "discoveredAttack",
                          "hangingPiece", "sacrifice", "deflection", "backRankMate", "promotion",
                          "endgame", "rookEndgame", "pawnEndgame", "trappedPiece", "defensiveMove", "quietMove"]
}

// MARK: - Aperturas (lichess-org/chess-openings, dominio público)

struct AperturaLinea: Codable, Identifiable, Hashable {
    let eco: String
    let n: String
    let san: String
    let uci: String
    let es: String?     // nombre en español

    var id: String { eco + n + uci }
    /// Nombre en el idioma de la app: español del propio JSON, el resto de `aperturas.json` del .lproj.
    var nombre: String {
        if Notacion.idioma == "es" { return es ?? n }
        return NombresAperturas.tabla[n] ?? n
    }
    var jugadas: [String] { uci.split(separator: " ").map(String.init) }
    var sanesLista: [String] { san.split(separator: " ").map(String.init) }
    /// «Defensa Siciliana» de «Sicilian Defense: Najdorf Variation»
    var familia: String { String(nombre.split(separator: ":").first ?? Substring(nombre)) }
    var variante: String {
        let partes = nombre.split(separator: ":", maxSplits: 1)
        return partes.count > 1 ? partes[1].trimmingCharacters(in: .whitespaces) : String(localized: "Línea principal")
    }
}

/// Traducciones de los nombres de aperturas (clave: nombre inglés de lichess).
enum NombresAperturas {
    static let tabla: [String: String] = {
        guard let url = Bundle.main.url(forResource: "aperturas", withExtension: "json"),
              let datos = try? Data(contentsOf: url),
              let t = try? JSONDecoder().decode([String: String].self, from: datos) else { return [:] }
        return t
    }()
}

// MARK: - Lecciones

struct PasoLeccion: Codable, Hashable {
    let fen: String
    let texto: String
    /// Jugadas UCI: alumno, respuesta, alumno… (nil = solo explicación).
    let solucion: [String]?
    /// Se acepta cualquier jugada que dé mate.
    let mate: Bool?
    /// Jugadas alternativas que también se dan por buenas en el primer movimiento.
    let alternativas: [String]?
    let explicacion: String
    /// Flechas de ayuda «e2e4».
    let flechas: [String]?
}

struct Leccion: Codable, Identifiable, Hashable {
    let id: String
    let nivel: Int
    let titulo: String
    let resumen: String
    let intro: String
    let pasos: [PasoLeccion]
}

enum NivelLeccion: Int, CaseIterable, Identifiable {
    case iniciacion = 1, basico, tactica, estrategia, finales
    var id: Int { rawValue }
    var nombre: String {
        switch self {
        case .iniciacion: String(localized: "Iniciación")
        case .basico: String(localized: "Básico")
        case .tactica: String(localized: "Táctica")
        case .estrategia: String(localized: "Estrategia")
        case .finales: String(localized: "Finales")
        }
    }
    var icono: String {
        switch self {
        case .iniciacion: "figure.walk"
        case .basico: "graduationcap"
        case .tactica: "bolt"
        case .estrategia: "map"
        case .finales: "flag.checkered"
        }
    }
}

// MARK: - Carga

enum Biblioteca {
    static let problemas: [Problema] = cargar("puzzles")
    static let aperturas: [AperturaLinea] = cargar("openings")
    static let lecciones: [Leccion] = cargar("lecciones")

    struct Familia: Identifiable {
        let nombre: String
        let lineas: [AperturaLinea]
        var id: String { nombre }
    }

    static let familiasAperturas: [Familia] = {
        let grupos = Dictionary(grouping: aperturas, by: \.familia)
        return grupos.map { Familia(nombre: $0.key, lineas: $0.value.sorted { $0.jugadas.count < $1.jugadas.count }) }
            .sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
    }()

    /// Nombre de la apertura de una partida (la línea más larga que coincide).
    static func apertura(de jugadas: [String]) -> AperturaLinea? {
        var mejor: AperturaLinea?
        for a in aperturas {
            let j = a.jugadas
            if j.count <= jugadas.count, Array(jugadas.prefix(j.count)) == j,
               j.count > (mejor?.jugadas.count ?? 0) { mejor = a }
        }
        return mejor
    }

    private static func cargar<T: Decodable>(_ nombre: String) -> [T] {
        guard let url = Bundle.main.url(forResource: nombre, withExtension: "json"),
              let datos = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: datos)) ?? []
    }
}
