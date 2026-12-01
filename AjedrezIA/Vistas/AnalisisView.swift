import SwiftUI
import Charts
import ChessKit

enum CalidadJugada: Int {
    case mejor, buena, imprecision, error, grave

    var simbolo: String {
        switch self {
        case .mejor: "★"
        case .buena: ""
        case .imprecision: "?!"
        case .error: "?"
        case .grave: "??"
        }
    }
    var nombre: String {
        switch self {
        case .mejor: "la mejor jugada"
        case .buena: "buena"
        case .imprecision: "imprecisión"
        case .error: "error"
        case .grave: "error grave"
        }
    }
    var tono: TonoDuo {
        switch self {
        case .mejor, .buena: .acierto
        case .imprecision, .error: .aviso
        case .grave: .fallo
        }
    }
    var titulo: String {
        switch self {
        case .mejor: String(localized: "¡Excelente!")
        case .buena: String(localized: "Buena jugada")
        case .imprecision: String(localized: "Imprecisión")
        case .error: String(localized: "Error")
        case .grave: String(localized: "¡Error grave!")
        }
    }
    var color: Color {
        switch self {
        case .mejor: .green
        case .buena: .primary
        case .imprecision: .yellow
        case .error: .orange
        case .grave: .red
        }
    }
}

@MainActor
@Observable
final class ModeloAnalisis {
    let partida: Partida
    let colorAlumno: Piece.Color?
    var evals: [Evaluacion?]
    var calidades: [Int: CalidadJugada] = [:]
    var perdidas: [Int: Double] = [:]
    var progreso = 0.0
    var analizando = false
    var terminado = false
    var vista: Int? = 0
    let profesor = ConversacionProfesor()

    init(partida: Partida, colorAlumno: Piece.Color?) {
        self.partida = partida
        self.colorAlumno = colorAlumno
        evals = Array(repeating: nil, count: partida.jugadas.count + 1)
    }

    var indice: Int { vista ?? partida.jugadas.count }
    var tablero: EstadoTablero { partida.tablero(tras: indice) }

    func analizar() async {
        guard !analizando, !terminado else { return }
        analizando = true
        let n = partida.jugadas.count
        var t = EstadoTablero(fen: partida.fenInicial)
        for i in 0...n {
            if i > 0 { t.jugar(partida.jugadas[i - 1]) }
            if let r = t.resultado {
                let cp = r == "1-0" ? 10_000 : r == "0-1" ? -10_000 : 0
                evals[i] = Evaluacion(cp: cp, mate: nil, profundidad: 0, linea: [])
            } else {
                evals[i] = await Motor.compartido.analizar(fen: t.fen, profundidad: 14, tiempoMs: 500).first
            }
            progreso = Double(i + 1) / Double(n + 1)
        }
        calcularCalidades()
        analizando = false
        terminado = true
    }

    private func calcularCalidades() {
        var t = EstadoTablero(fen: partida.fenInicial)
        for (i, u) in partida.jugadas.enumerated() {
            let blancas = t.turno == .white
            if let a = evals[i], let d = evals[i + 1] {
                let perdida = max(0, a.probabilidad(blancas: blancas) - d.probabilidad(blancas: blancas))
                perdidas[i] = perdida
                if a.mejor == u { calidades[i] = .mejor }
                else if perdida >= 30 { calidades[i] = .grave }
                else if perdida >= 20 { calidades[i] = .error }
                else if perdida >= 10 { calidades[i] = .imprecision }
                else { calidades[i] = .buena }
            }
            t.jugar(u)
        }
    }

    /// Precisión al estilo Lichess (0-100) de cada bando.
    func precision(_ color: Piece.Color) -> Int? {
        let primero = partida.fenInicial.split(separator: " ").dropFirst().first == "b" ? 1 : 0
        let valores = perdidas.filter { ($0.key + primero) % 2 == (color == .white ? 0 : 1) }.map {
            min(100, max(0, 103.1668 * exp(-0.04354 * $0.value) - 3.1669))
        }
        guard !valores.isEmpty else { return nil }
        return Int(valores.reduce(0, +) / Double(valores.count))
    }

    func cuenta(_ c: CalidadJugada, _ color: Piece.Color) -> Int {
        let primero = partida.fenInicial.split(separator: " ").dropFirst().first == "b" ? 1 : 0
        return calidades.filter { $0.value == c && ($0.key + primero) % 2 == (color == .white ? 0 : 1) }.count
    }

    /// Jugada que llevó a la posición vista.
    var jugadaVista: (indice: Int, san: String, calidad: CalidadJugada?, mejor: String?)? {
        guard indice > 0 else { return nil }
        let i = indice - 1
        let antes = partida.tablero(tras: i)
        let san = antes.san(de: partida.jugadas[i]).map { Notacion.mostrar($0) } ?? partida.jugadas[i]
        let mejor = evals[i]?.mejor.flatMap { antes.san(de: $0) }.map { Notacion.mostrar($0) }
        return (i, san, calidades[i], mejor)
    }

    func explicarVista() {
        guard let j = jugadaVista else { return }
        let antes = partida.tablero(tras: j.indice)
        let uci = partida.jugadas[j.indice]
        var despues = antes
        despues.jugar(uci)
        let deAlumno = colorAlumno.map { $0 == antes.turno } ?? true
        Task {
            let ea = await Motor.compartido.analizar(fen: antes.fen, profundidad: 15, tiempoMs: 600, multipv: 3)
            var ed: [Evaluacion] = []
            if !despues.terminada { ed = await Motor.compartido.analizar(fen: despues.fen, profundidad: 15, tiempoMs: 600) }
            await profesor.pedir(String(localized: "Explícame \(j.san)"), peticion: Profesor.explicarJugada(
                antes: antes, uci: uci, evalAntes: ea, evalDespues: ed, calidad: j.calidad?.nombre, deAlumno: deAlumno))
        }
    }

    func resumen() {
        var momentos: [String] = []
        var t = EstadoTablero(fen: partida.fenInicial)
        for (i, u) in partida.jugadas.enumerated() {
            if let c = calidades[i], c.rawValue >= CalidadJugada.error.rawValue {
                let san = t.san(de: u).map { Notacion.mostrar($0, estilo: .inglesa) } ?? u
                let mejor = evals[i]?.mejor.flatMap { t.san(de: $0) }.map { Notacion.mostrar($0, estilo: .inglesa) } ?? "?"
                let num = Partida.textoJugadas(Array(partida.sanes.prefix(i + 1)), fen: partida.fenInicial)
                    .split(separator: " ").suffix(2).joined(separator: " ")
                momentos.append("- \(num): \(san) fue \(c.nombre) de las \(t.turno.nombre) (\(evals[i]?.texto ?? "") → \(evals[i + 1]?.texto ?? "")). Lo mejor era \(mejor).")
            }
            t.jugar(u)
        }
        Task {
            await profesor.pedir(String(localized: "Resumen de la partida"), peticion: Profesor.resumenPartida(partida, colorAlumno: colorAlumno, errores: momentos))
        }
    }
}

struct AnalisisPartidaView: View {
    @State private var modelo: ModeloAnalisis
    @Environment(\.colorScheme) private var esquema

    init(partida: Partida, colorAlumno: Piece.Color?) {
        _modelo = State(initialValue: ModeloAnalisis(partida: partida, colorAlumno: colorAlumno))
    }

    var body: some View {
        DisposicionTablero {
            HStack(spacing: 6) {
                BarraEvaluacion(evaluacion: modelo.evals[modelo.indice], blancasAbajo: modelo.colorAlumno != .black)
                TableroView(
                    tablero: modelo.tablero,
                    blancasAbajo: modelo.colorAlumno != .black,
                    ultima: modelo.indice > 0 ? modelo.partida.jugadas[modelo.indice - 1] : nil,
                    flechas: flechas,
                    interactivo: false
                )
            }
        } panel: {
            panel
        }
        .navigationTitle(Biblioteca.apertura(de: modelo.partida.jugadas)?.nombre ?? String(localized: "Análisis"))
        .task { await modelo.analizar() }
    }

    /// Verde: lo que habría sido mejor que la jugada vista. Azul: la mejor jugada desde aquí
    /// (cuando la jugada vista ya era la mejor o es la posición inicial).
    private var flechas: [Flecha] {
        guard modelo.terminado else { return [] }
        if let j = modelo.jugadaVista, let c = j.calidad, c != .mejor,
           let m = modelo.evals[j.indice]?.mejor, m != modelo.partida.jugadas[j.indice] {
            return [Flecha(m, color: .green)]
        }
        guard let m = modelo.evals[modelo.indice]?.mejor else { return [] }
        return [Flecha(m, color: .blue)]
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if modelo.analizando {
                ProgressView(value: modelo.progreso) { Text("Stockfish está analizando la partida…").font(.callout) }
            } else if modelo.terminado {
                resumenPrecision
            }
            grafica.frame(height: 90)
            HStack {
                NavegacionView(total: modelo.partida.jugadas.count, seleccion: $modelo.vista)
                Spacer()
                Text(modelo.partida.resultado ?? "*").font(.headline.monospacedDigit())
            }
            .seccionDeFoco()
            if let j = modelo.jugadaVista, modelo.terminado, let c = j.calidad {
                bannerJugada(j.indice, c)
            }
            if let e = modelo.tablero.explicacionFinal {
                BannerDuo(tono: e.esMate ? .fallo : .aviso, titulo: e.esMate ? String(localized: "Jaque mate") : String(localized: "Rey ahogado")) {
                    Text(e.texto).font(.callout)
                } botones: { EmptyView() }
            }
            HStack(alignment: .top, spacing: 12) {
                ListaJugadasView(sanes: modelo.partida.sanes, fen: modelo.partida.fenInicial, seleccion: $modelo.vista,
                                 simbolos: modelo.calidades.compactMapValues { $0.simbolo.isEmpty ? nil : $0.simbolo },
                                 colores: modelo.calidades.mapValues(\.color))
                    .frame(minWidth: ListaJugadasView.ancho.min, maxWidth: ListaJugadasView.ancho.max, maxHeight: ListaJugadasView.alto)
                VStack(alignment: .leading, spacing: Espacio.botones) {
                    Button { modelo.resumen() } label: { Label("Resumen con IA", systemImage: "text.badge.star") }
                        .disabled(!modelo.terminado)
                    #if !os(tvOS)
                    ShareLink(item: modelo.partida.pgn) { Label("Compartir PGN", systemImage: "square.and.arrow.up") }
                    #endif
                }
                .buttonStyle(.bordered)
            }
            .seccionDeFoco()
            ChatProfesorView(conversacion: modelo.profesor) {
                Profesor.contexto(modelo.tablero, analisis: modelo.evals[modelo.indice].map { [$0] } ?? [])
            }
            .frame(minHeight: 180)
        }
    }

    private func bannerJugada(_ i: Int, _ c: CalidadJugada) -> some View {
        let antes = modelo.partida.tablero(tras: i)
        let uci = modelo.partida.jugadas[i]
        let mejor = modelo.evals[i]?.mejor
        return BannerDuo(tono: c.tono, titulo: c.titulo) {
            VStack(alignment: .leading, spacing: 12) {
                FilaFichas(etiqueta: String(localized: "Jugada"), fichas: [antes.ficha(uci)], color: c.tono.principal,
                           etiquetaColor: c.tono.texto(esquema))
                if let m = mejor, c != .mejor, m != uci, antes.esLegal(m) {
                    FilaFichas(etiqueta: String(localized: "Lo mejor era · flecha verde"), fichas: [antes.ficha(m)], color: Duo.verde,
                               etiquetaColor: c.tono.texto(esquema))
                }
            }
        } botones: {
            Button("Explícamelo") { modelo.explicarVista() }
                .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
        }
    }

    private var resumenPrecision: some View {
        HStack(spacing: 20) {
            ForEach([Piece.Color.white, .black], id: \.self) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Text(c == .white ? modelo.partida.blancas : modelo.partida.negras).font(.caption.bold())
                    if let p = modelo.precision(c) { Text("Precisión \(p) %").font(.callout) }
                    Text("\(modelo.cuenta(.imprecision, c)) ?!  ·  \(modelo.cuenta(.error, c)) ?  ·  \(modelo.cuenta(.grave, c)) ??")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var grafica: some View {
        Chart {
            ForEach(Array(modelo.evals.enumerated()), id: \.offset) { i, e in
                if let e {
                    AreaMark(x: .value("Jugada", i), yStart: .value("Base", 0),
                             yEnd: .value("Ventaja", Double(max(-1000, min(1000, e.puntos))) / 100))
                        .foregroundStyle(Color.gray.opacity(0.35))
                    LineMark(x: .value("Jugada", i), y: .value("Ventaja", Double(max(-1000, min(1000, e.puntos))) / 100))
                        .foregroundStyle(Color.primary)
                }
            }
            RuleMark(x: .value("Actual", modelo.indice)).foregroundStyle(Color.accentColor)
            RuleMark(y: .value("Igualdad", 0)).foregroundStyle(Color.secondary.opacity(0.5))
        }
        .chartYScale(domain: -10...10)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

/// Pestaña «Analizar»: partidas guardadas o un PGN pegado.
struct AnalizarView: View {
    @State private var pgn = ""
    @State private var partidaPegada: Partida?
    @State private var error: String?
    @State private var seleccion = Set<UUID>()
    private var archivo: Archivo { Archivo.compartido }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    #if os(tvOS)
                    TextField("Pega aquí un PGN o las jugadas", text: $pgn)
                    #else
                    TextEditor(text: $pgn)
                        .frame(minHeight: 90)
                        .font(.callout.monospaced())
                        .overlay(alignment: .topLeading) {
                            if pgn.isEmpty {
                                Text("Pega aquí un PGN o las jugadas (1. e4 e5 2. Cf3…)").foregroundStyle(.secondary).padding(6).allowsHitTesting(false)
                            }
                        }
                    #endif
                    Button {
                        let opciones = [Partida.desdePGN(pgn), Partida.desdePGN(Self.deEspanol(pgn))].compactMap { $0 }
                        if let p = opciones.max(by: { $0.jugadas.count < $1.jugadas.count }) {
                            partidaPegada = p; error = nil
                        } else {
                            error = String(localized: "No he podido leer las jugadas.")
                        }
                    } label: { Label("Analizar este PGN", systemImage: "chart.xyaxis.line") }
                    .disabled(pgn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let error { Text(error).foregroundStyle(.red).font(.callout) }
                } header: { Text("PGN") }

                Section("Tus partidas") {
                    if archivo.partidas.isEmpty {
                        Text("Aquí aparecerán las partidas que juegues contra Stockfish y las online terminadas.").foregroundStyle(.secondary)
                    }
                    ForEach(archivo.partidas) { g in
                        NavigationLink(value: g) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.titulo).font(.body)
                                Text("\(g.partida.fecha.formatted(date: .abbreviated, time: .shortened)) · \(g.partida.resultado ?? "*") · \(g.partida.jugadas.count / 2 + g.partida.jugadas.count % 2) jugadas")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    #if !os(tvOS)
                    .onDelete { idx in archivo.borrar(Set(idx.map { archivo.partidas[$0].id })) }
                    #endif
                }
            }
            .navigationTitle("Analizar")
            .navigationDestination(for: Archivo.Guardada.self) { g in
                AnalisisPartidaView(partida: g.partida, colorAlumno: g.colorAlumno == "b" ? .black : g.colorAlumno == "w" ? .white : nil)
            }
            .task {
                // `-pgnPrueba "1. e4 e5 …"`: abre directamente el análisis de esa partida (capturas).
                if partidaPegada == nil, let p = UserDefaults.standard.string(forKey: "pgnPrueba") {
                    pgn = p
                    partidaPegada = Partida.desdePGN(p)
                }
            }
            .navigationDestination(item: $partidaPegada) { p in
                AnalisisPartidaView(partida: p, colorAlumno: nil)
            }
        }
    }

    /// Pasa las letras españolas de las piezas (R D T A C) a inglesas para leer el PGN.
    static func deEspanol(_ s: String) -> String {
        var r = ""
        var anterior: Character = " "
        for ch in s {
            // Solo se cambian las mayúsculas que empiezan una jugada o siguen a un número de jugada.
            if " .".contains(anterior), let c = ["R": "K", "D": "Q", "T": "R", "A": "B", "C": "N"][String(ch)] {
                r += c
            } else {
                r.append(ch)
            }
            anterior = ch
        }
        return r
    }
}

extension Partida: Hashable {
    func hash(into h: inout Hasher) {
        h.combine(fenInicial)
        h.combine(jugadas)
    }
}

extension Partida: Identifiable {
    var id: String { fenInicial + jugadas.joined() }
}
