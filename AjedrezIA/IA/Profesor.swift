import Foundation
import Observation
import ChessKit

/// Prepara lo que se le manda a la IA. La IA nunca calcula sola: siempre recibe la posición,
/// las jugadas legales y lo que dice Stockfish, y se le pide que se apoye en eso.
enum Profesor {

    /// Idioma de la app, en inglés, para decirle a la IA en qué idioma contestar.
    static var nombreIdioma: String {
        switch Notacion.idioma {
        case "es": "Spanish (Spain)"
        case "en": "English"
        case "fr": "French"
        case "de": "German"
        case "it": "Italian"
        case "pt": "Portuguese (Brazil)"
        case "ja": "Japanese"
        case "ko": "Korean"
        case "zh": "Traditional Chinese"
        case "ru": "Russian"
        case "ar": "Arabic"
        case "hi": "Hindi"
        case "tr": "Turkish"
        default: "English"
        }
    }

    static var sistema: String {
        let estilo = EstiloNotacion.actual
        let ejemplo = Notacion.mostrar("Nf3", estilo: estilo) + ", " + Notacion.mostrar("Qxd5", estilo: estilo)
        let letras: String
        switch estilo {
        case .figuras: letras = "figurine algebraic notation (♔ ♕ ♖ ♗ ♘), for example \(ejemplo)"
        default:
            let t = estilo == .inglesa ? nil : Notacion.letrasLocales
            let pares = t.map { t in ["K", "Q", "R", "B", "N"].map { "\(t[Character($0)] ?? $0) = \($0)" }.joined(separator: ", ") }
            letras = "algebraic notation with these piece letters" + (pares.map { " (\($0))" } ?? " (K, Q, R, B, N)") + ", for example \(ejemplo)"
        }
        return """
        You are a patient, friendly and clear chess teacher. Always answer in \(nombreIdioma), whatever the language of the data below.
        Your student is learning: explain the ideas (threats, undefended pieces, weak squares, plans) in simple words and short sentences, without unnecessary jargon.
        Write moves in \(letras). The data I send you uses standard English SAN (K, Q, R, B, N) and UCI; convert the moves to the notation above when you write them.
        Each message includes the position (FEN and a board diagram with uppercase = White), the legal moves and usually Stockfish's analysis. The data is written in Spanish.
        Stockfish's analysis is reliable: rely on it and do not contradict it. Do not invent moves: only mention legal moves or moves from the engine lines. If you are not sure about something, say so.
        The evaluation is in pawns from White's point of view (+1.00 = White is a pawn ahead; M3 = mate in 3).
        Be brief unless asked for more detail: normally 3 to 8 sentences. You may use short lists and **bold**.
        """
    }

    /// Bloque con la posición para cualquier pregunta.
    static func contexto(_ t: EstadoTablero, analisis: [Evaluacion] = [], titulo: String = "Posición actual") -> String {
        var s = "\(titulo)\nFEN: \(t.fen)\nLe toca mover a las \(t.turno.nombre).\n\(t.dibujo)\n"
        let legales = t.jugadasLegales.compactMap { u in t.san(de: u).map { Notacion.mostrar($0, estilo: .inglesa) } }
        s += "Jugadas legales (\(legales.count)): \(legales.joined(separator: ", "))\n"
        if let fin = t.descripcionFinal { s += "La partida ha terminado: \(fin)\n" }
        if let e = t.explicacionFinal { s += "Por qué: \(e.texto) (en el tablero se ven con ✕ las casillas atacadas)\n" }
        s += lineasMotor(t, analisis)
        return s
    }

    static func lineasMotor(_ t: EstadoTablero, _ analisis: [Evaluacion]) -> String {
        guard !analisis.isEmpty else { return "" }
        var s = "Análisis de Stockfish:\n"
        for (i, e) in analisis.prefix(3).enumerated() {
            let sanes = t.sanes(de: Array(e.linea.prefix(8)))
            s += "  \(i + 1). \(e.texto) (profundidad \(e.profundidad)): \(Notacion.linea(sanes, fen: t.fen, estilo: .inglesa))\n"
        }
        return s
    }

    // MARK: Peticiones

    static func explicarJugada(antes: EstadoTablero, uci: String, evalAntes: [Evaluacion], evalDespues: [Evaluacion],
                               calidad: String?, deAlumno: Bool) -> String {
        let san = antes.san(de: uci).map { Notacion.mostrar($0, estilo: .inglesa) } ?? uci
        var despues = antes
        despues.jugar(uci)
        var s = contexto(antes, analisis: evalAntes, titulo: "Posición antes de la jugada")
        s += "\nSe jugó \(san) (juegan las \(antes.turno.nombre)"
        s += deAlumno ? ", es la jugada del alumno).\n" : ").\n"
        if let e = evalDespues.first {
            s += "Después de \(san), Stockfish evalúa \(e.texto) y la mejor respuesta es: \(Notacion.linea(despues.sanes(de: Array(e.linea.prefix(6))), fen: despues.fen, estilo: .inglesa)).\n"
        }
        if let calidad { s += "Clasificación de la jugada según el motor: \(calidad).\n" }
        s += "\nExplica por qué \(san) es buena o mala, qué amenaza o qué permite al rival, y, si no era la mejor, qué idea tenía la mejor jugada del motor. Termina con un consejo breve que el alumno pueda aplicar en otras partidas."
        return s
    }

    static func pista(_ t: EstadoTablero, analisis: [Evaluacion]) -> String {
        contexto(t, analisis: analisis) + """

        El alumno pide una pista. NO le digas la jugada ni la pieza exacta que debe mover. \
        Dale una pista de 1 o 2 frases que le haga fijarse en lo importante (una pieza rival sin defender, una amenaza, una columna abierta, el rey rival expuesto…), basándote en la mejor jugada de Stockfish.
        """
    }

    static func pistaProblema(_ t: EstadoTablero, solucion: [String], temas: [String]) -> String {
        let sanes = t.sanes(de: solucion)
        return contexto(t) + """

        Es un problema táctico. La solución es: \(Notacion.linea(sanes, fen: t.fen, estilo: .inglesa)). Temas: \(temas.joined(separator: ", ")).
        El alumno pide una pista. NO reveles la primera jugada ni la pieza que la hace. \
        Dale una pista de 1 o 2 frases sobre la idea (qué pieza rival está mal colocada, qué tema táctico buscar…).
        """
    }

    static func explicarProblema(_ t: EstadoTablero, solucion: [String], temas: [String]) -> String {
        let sanes = t.sanes(de: solucion)
        return contexto(t) + """

        Es un problema táctico ya resuelto. La solución es: \(Notacion.linea(sanes, fen: t.fen, estilo: .inglesa)). Temas: \(temas.joined(separator: ", ")).
        Explica la idea de la solución paso a paso: por qué funciona la primera jugada, qué no puede hacer el rival y cómo reconocer este patrón en otras partidas.
        """
    }

    static func resumenPartida(_ partida: Partida, colorAlumno: Piece.Color?, errores: [String]) -> String {
        var s = "Partida completa (PGN):\n\(partida.pgn)\n\n"
        if let c = colorAlumno { s += "El alumno jugó con las \(c.nombre).\n" }
        if !errores.isEmpty {
            s += "Momentos clave según Stockfish:\n" + errores.joined(separator: "\n") + "\n"
        }
        s += "\nHaz un comentario de la partida como profesor: cómo fue la apertura, cuáles fueron los momentos decisivos y por qué, y los 3 aspectos que el alumno debería trabajar. Sé concreto y cita jugadas."
        return s
    }

    static func ideaApertura(_ a: AperturaLinea) -> String {
        let sanes = a.sanesLista
        return """
        Apertura: \(a.nombre) (ECO \(a.eco)).
        Jugadas: \(Notacion.linea(sanes, fen: fenEstandar, estilo: .inglesa))

        Explica a un aficionado las ideas de esta apertura: qué busca cada bando, los planes típicos después de estas jugadas, una trampa o error común que deba conocer y para qué tipo de jugador es recomendable.
        """
    }

    static func ideaLeccion(_ l: Leccion, paso: PasoLeccion, t: EstadoTablero) -> String {
        contexto(t) + "\nEstamos en la lección «\(l.titulo)». El ejercicio dice: \(paso.texto)\n"
    }
}

/// Conversación con el profesor sobre una posición. El contexto se vuelve a calcular en cada pregunta.
@MainActor
@Observable
final class ConversacionProfesor {
    var mensajes: [MensajeIA] = []
    var pensando = false
    var error: String?

    /// Mensaje de usuario con el contexto completo (no se muestra; en pantalla se ve `visible`).
    func preguntar(_ visible: String, contexto: String) async {
        let completo = contexto.isEmpty ? visible : contexto + "\n\nPregunta del alumno: " + visible
        await enviar(visible: visible, completo: completo)
    }

    /// Peticiones preparadas (explicar jugada, pista…).
    func pedir(_ titulo: String, peticion: String) async {
        await enviar(visible: titulo, completo: peticion)
    }

    private var historialCompleto: [MensajeIA] = []

    /// Proveedor al que hay que pedir permiso antes de enviar (se enseña un aviso en el chat).
    var pidePermiso: ProveedorIA?
    private var pendiente: (visible: String, completo: String)?

    /// El alumno acepta: se guarda el permiso y se manda lo que estaba esperando.
    func permitir() async {
        guard let p = pidePermiso else { return }
        p.permitido = true
        pidePermiso = nil
        if let e = pendiente { pendiente = nil; await enviar(visible: e.visible, completo: e.completo) }
    }

    func denegar() {
        if let p = pidePermiso { error = ErrorIA.sinPermiso(p).localizedDescription }
        pidePermiso = nil
        pendiente = nil
    }

    private func enviar(visible: String, completo: String) async {
        error = nil
        let proveedor = ProveedorIA.actual
        if proveedor.configurado, !proveedor.permitido {
            // Nada sale del dispositivo hasta que el alumno lo permita.
            pendiente = (visible, completo)
            pidePermiso = proveedor
            return
        }
        mensajes.append(MensajeIA(rol: .usuario, texto: visible))
        historialCompleto.append(MensajeIA(rol: .usuario, texto: completo))
        pensando = true
        defer { pensando = false }
        do {
            let r = try await ServicioIA.enviar(PeticionIA(sistema: Profesor.sistema, mensajes: Array(historialCompleto.suffix(12))))
            mensajes.append(MensajeIA(rol: .asistente, texto: r))
            historialCompleto.append(MensajeIA(rol: .asistente, texto: r))
        } catch {
            self.error = error.localizedDescription
            historialCompleto.removeLast()
            mensajes.removeLast()
        }
    }

    func limpiar() {
        mensajes = []
        historialCompleto = []
        error = nil
    }
}
