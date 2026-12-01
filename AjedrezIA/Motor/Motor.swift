import Foundation
import ChessKitEngine

/// Evaluación de Stockfish, siempre desde el punto de vista de las blancas.
struct Evaluacion: Equatable, Sendable {
    var cp: Int?            // centipeones (+ = ventaja blanca)
    var mate: Int?          // + blancas dan mate en n, − negras
    var profundidad: Int
    var linea: [String]     // UCI

    var mejor: String? { linea.first }

    /// Número comparable (los mates valen ±10 000).
    var puntos: Int {
        if let m = mate { return m > 0 ? 10_000 - m * 10 : -10_000 - m * 10 }
        return cp ?? 0
    }

    var texto: String {
        if let m = mate { return m > 0 ? "M\(m)" : "-M\(-m)" }
        if let c = cp, abs(c) >= 10_000 { return c > 0 ? "1-0" : "0-1" }
        let v = Double(cp ?? 0) / 100
        return v > 0 ? String(format: "+%.2f", v) : String(format: "%.2f", v)
    }

    /// Para la barra de evaluación: 0 (gana negras) … 1 (gana blancas).
    var fraccionBlancas: Double {
        if let m = mate { return m > 0 ? 1 : 0 }
        let c = Double(cp ?? 0)
        return 1 / (1 + exp(-c / 400))
    }

    /// Probabilidad aproximada de ganar (fórmula de Lichess), 0…100, para el bando indicado.
    func probabilidad(blancas: Bool) -> Double {
        let p: Double
        if let m = mate { p = m > 0 ? 100 : 0 }
        else { p = 50 + 50 * (2 / (1 + exp(-0.00368208 * Double(cp ?? 0))) - 1) }
        return blancas ? p : 100 - p
    }
}

/// Niveles de la partida contra Stockfish.
enum NivelMotor {
    static let nombres = [
        1: String(localized: "Principiante (≈500)"), 2: String(localized: "Novato (≈700)"), 3: String(localized: "Aficionado (≈900)"), 4: String(localized: "Club bajo (≈1100)"),
        5: String(localized: "Club (≈1350)"), 6: String(localized: "Club fuerte (≈1550)"), 7: String(localized: "Avanzado (≈1750)"), 8: String(localized: "Experto (≈2000)"),
        9: String(localized: "Maestro (≈2300)"), 10: String(localized: "Stockfish a tope"),
    ]

    static func opciones(_ nivel: Int) -> (opciones: [(String, String)], go: EngineCommand) {
        switch nivel {
        case ...4:
            let skill = [0, 2, 4, 6][max(0, nivel - 1)]
            let depth = [1, 2, 4, 6][max(0, nivel - 1)]
            return ([("UCI_LimitStrength", "false"), ("Skill Level", "\(skill)"), ("MultiPV", "1")],
                    .go(depth: depth, movetime: 400))
        case 10:
            return ([("UCI_LimitStrength", "false"), ("Skill Level", "20"), ("MultiPV", "1")],
                    .go(movetime: 1500))
        default:
            let elo = [5: 1350, 6: 1550, 7: 1750, 8: 2000, 9: 2300][nivel] ?? 1500
            return ([("Skill Level", "20"), ("UCI_LimitStrength", "true"), ("UCI_Elo", "\(elo)"), ("MultiPV", "1")],
                    .go(movetime: 600))
        }
    }
}

/// Stockfish 17 dentro de la app. Solo hay un motor y las búsquedas se hacen de una en una.
actor Motor {
    static let compartido = Motor()

    private let engine = Engine(type: .stockfish)
    private var arrancado = false
    private var lectura: Task<Void, Never>?

    private var ocupado = false
    private var cola: [CheckedContinuation<Void, Never>] = []

    private var recogiendo = false
    private var infos: [Int: EngineResponse.Info] = [:]
    private var esperaBest: CheckedContinuation<String?, Never>?
    private var bestPendiente: String??
    private var numeroBusqueda = 0

    func arrancar() async {
        guard !arrancado else { return }
        arrancado = true
        let nucleos = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount - 1))
        await engine.start(coreCount: nucleos)
        if let flujo = await engine.responseStream {
            lectura = Task.detached { [weak self] in
                for await r in flujo { await self?.recibir(r) }
            }
        }
        for _ in 0..<150 {
            if await engine.isRunning { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        await engine.send(command: .setoption(id: "Hash", value: "64"))
    }

    func nuevaPartida() async {
        await arrancar()
        await adquirir()
        await engine.send(command: .ucinewgame)
        liberar()
    }

    /// Mejor jugada para el nivel elegido.
    func jugada(fen: String, nivel: Int) async -> String? {
        let (op, go) = NivelMotor.opciones(nivel)
        return await buscar(fen: fen, opciones: op, go: go).mejor
    }

    /// Análisis completo (las `multipv` mejores líneas).
    func analizar(fen: String, profundidad: Int = 16, tiempoMs: Int = 800, multipv: Int = 1) async -> [Evaluacion] {
        let op = [("UCI_LimitStrength", "false"), ("Skill Level", "20"), ("MultiPV", "\(multipv)")]
        let r = await buscar(fen: fen, opciones: op, go: .go(depth: profundidad, movetime: tiempoMs))
        let blancas = fen.split(separator: " ").dropFirst().first != "b"
        var evals = r.infos.keys.sorted().compactMap { k -> Evaluacion? in
            guard let i = r.infos[k] else { return nil }
            return Motor.evaluacion(i, blancasMueven: blancas)
        }
        // Posición terminada (mate o ahogado): Stockfish no da línea.
        if evals.isEmpty, let mejor = r.mejor, mejor != "(none)" {
            evals = [Evaluacion(cp: 0, mate: nil, profundidad: 0, linea: [mejor])]
        }
        return evals
    }

    // MARK: - Interno

    private func buscar(fen: String, opciones: [(String, String)], go: EngineCommand) async -> (mejor: String?, infos: [Int: EngineResponse.Info]) {
        await arrancar()
        await adquirir()
        defer { liberar() }

        for (k, v) in opciones { await engine.send(command: .setoption(id: k, value: v)) }
        infos = [:]
        bestPendiente = nil
        recogiendo = true
        numeroBusqueda += 1
        let mio = numeroBusqueda
        await engine.send(command: .position(.fen(fen)))
        await engine.send(command: go)

        // Seguridad: si en mucho tiempo no contesta, se le pide que pare.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            await self?.pararSiSigue(mio)
        }

        let mejor: String?
        if let b = bestPendiente {
            mejor = b
        } else {
            mejor = await withCheckedContinuation { esperaBest = $0 }
        }
        // Las últimas líneas «info» pueden llegar justo después de «bestmove».
        try? await Task.sleep(for: .milliseconds(30))
        recogiendo = false
        return (mejor == "(none)" ? nil : mejor, infos)
    }

    private func pararSiSigue(_ n: Int) async {
        guard n == numeroBusqueda, esperaBest != nil else { return }
        await engine.send(command: .stop)
    }

    private func recibir(_ r: EngineResponse) {
        switch r {
        case .info(let i):
            guard recogiendo, let pv = i.pv, !pv.isEmpty, let d = i.depth, let s = i.score else { return }
            if s.lowerbound == true || s.upperbound == true { return }
            let k = i.multipv ?? 1
            if let previo = infos[k], (previo.depth ?? 0) > d { return }
            infos[k] = i
        case .bestmove(let m, _):
            if let c = esperaBest {
                esperaBest = nil
                c.resume(returning: m)
            } else if recogiendo {
                bestPendiente = .some(m)
            }
        default:
            break
        }
    }

    private func adquirir() async {
        if !ocupado { ocupado = true; return }
        await withCheckedContinuation { cola.append($0) }
    }

    private func liberar() {
        if cola.isEmpty { ocupado = false } else { cola.removeFirst().resume() }
    }

    private static func evaluacion(_ i: EngineResponse.Info, blancasMueven: Bool) -> Evaluacion {
        let signo = blancasMueven ? 1 : -1
        let cp = i.score?.cp.map { Int($0) * signo }
        let mate = i.score?.mate.map { $0 * signo }
        return Evaluacion(cp: mate == nil ? cp : nil, mate: mate, profundidad: i.depth ?? 0, linea: i.pv ?? [])
    }
}
