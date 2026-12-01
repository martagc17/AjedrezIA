import SwiftUI
import ChessKit

/// Partida contra Stockfish con el profesor al lado.
@MainActor
@Observable
final class ModeloJuego {
    struct Aviso {
        var texto: String
        var uci: String
        var antes: EstadoTablero
        var evalAntes: [Evaluacion]
        var evalDespues: [Evaluacion]
        /// La mejor respuesta del rival tras la jugada mala (UCI).
        var amenaza: String?
        /// Jugadas buenas que había en su lugar (UCI).
        var buenas: [String] = []
        var amenazaSAN: String?
        var buenasSAN: [String] = []
        var grave = false
    }

    var partida = Partida()
    var colorAlumno: Piece.Color = .white
    var nivel = 3
    var modoAprendizaje = true
    var empezada = false
    var vista: Int?
    var analisis: [Evaluacion] = []
    var pensando = false
    var flechas: [Flecha] = []
    var marcas: [Square: Color] = [:]
    var aviso: Aviso?
    var fin: String?
    let profesor = ConversacionProfesor()

    var tableroActual: EstadoTablero { partida.tablero() }
    var tablero: EstadoTablero { partida.tablero(tras: vista) }
    var turnoAlumno: Bool { tableroActual.turno == colorAlumno }
    var evaluacion: Evaluacion? { analisis.first }

    func empezar(color: Piece.Color, nivel: Int, aprendizaje: Bool) async {
        colorAlumno = color
        self.nivel = nivel
        modoAprendizaje = aprendizaje
        let rival = String(localized: "Stockfish (nivel \(nivel))")
        partida = Partida(blancas: color == .white ? String(localized: "Tú") : rival, negras: color == .black ? String(localized: "Tú") : rival)
        vista = nil; flechas = []; marcas = [:]; aviso = nil; fin = nil; analisis = []
        profesor.limpiar()
        empezada = true
        await Motor.compartido.nuevaPartida()
        await evaluar()
        if !turnoAlumno { await jugarMotor() }
    }

    func moverAlumno(_ uci: String) {
        guard vista == nil, turnoAlumno, fin == nil, aviso == nil, !pensando else { return }
        let antes = tableroActual
        guard antes.esLegal(uci) else { return }
        let evalAntes = analisis
        partida.jugadas.append(uci)
        flechas = []; marcas = [:]
        Task {
            await evaluar()
            if comprobarFinal() { return }
            if modoAprendizaje, let a = evalAntes.first, let d = analisis.first {
                let blancas = colorAlumno == .white
                let perdida = a.probabilidad(blancas: blancas) - d.probabilidad(blancas: blancas)
                if perdida >= 18 {
                    let san = antes.san(de: uci).map { Notacion.mostrar($0) } ?? uci
                    let texto = perdida >= 30
                        ? String(localized: "Cuidado: \(san) es un error grave. Tu rival puede aprovecharlo.")
                        : String(localized: "\(san) no es buena: empeora tu posición.")
                    var av = Aviso(texto: texto, uci: uci, antes: antes, evalAntes: evalAntes, evalDespues: analisis)
                    av.grave = perdida >= 30
                    marcarAviso(&av, blancas: blancas)
                    withAnimation(.spring(duration: 0.35)) { aviso = av }
                    return
                }
            }
            await jugarMotor()
        }
    }

    /// Flecha roja con la amenaza del rival y flechas verdes con las jugadas buenas que había.
    private func marcarAviso(_ av: inout Aviso, blancas: Bool) {
        let ahora = tableroActual
        if let a = av.evalDespues.first?.mejor, ahora.esLegal(a) {
            av.amenaza = a
            av.amenazaSAN = ahora.san(de: a).map { Notacion.mostrar($0) }
            // Si la amenaza es capturar una pieza, se marca esa pieza en rojo.
            if let p = UCI.partes(a), let victima = ahora.pieza(en: p.hasta), victima.color == colorAlumno {
                marcas[p.hasta] = .red
            }
        }
        if let mejor = av.evalAntes.first {
            let tope = mejor.probabilidad(blancas: blancas)
            av.buenas = av.evalAntes
                .filter { tope - $0.probabilidad(blancas: blancas) <= 8 }
                .compactMap(\.mejor)
                .filter { $0 != av.uci && av.antes.esLegal($0) }
                .prefix(2).map { $0 }
            av.buenasSAN = av.buenas.compactMap { av.antes.san(de: $0).map { Notacion.mostrar($0) } }
        }
        flechas = av.buenas.map { Flecha($0, color: .green) } + (av.amenaza.map { [Flecha($0, color: .red)] } ?? [])
    }

    func seguirTrasAviso() {
        aviso = nil; flechas = []; marcas = [:]
        Task { await jugarMotor() }
    }

    func jugarMotor() async {
        guard fin == nil, !turnoAlumno else { return }
        pensando = true
        let fen = tableroActual.fen
        // Un pequeño respiro para que la jugada no aparezca de golpe.
        try? await Task.sleep(for: .milliseconds(250))
        let u = await Motor.compartido.jugada(fen: fen, nivel: nivel)
        pensando = false
        guard let u, tableroActual.fen == fen, tableroActual.esLegal(u) else { return }
        partida.jugadas.append(u)
        await evaluar()
        _ = comprobarFinal()
    }

    func evaluar() async {
        let t = tableroActual
        if t.terminada { analisis = []; return }
        let fen = t.fen
        let r = await Motor.compartido.analizar(fen: fen, profundidad: 14, tiempoMs: 400, multipv: 2)
        if tableroActual.fen == fen { analisis = r }
    }

    @discardableResult
    private func comprobarFinal() -> Bool {
        let t = tableroActual
        guard let descripcion = t.descripcionFinal else { return false }
        fin = descripcion
        if case .checkmate(let perdedor) = t.estado, perdedor != colorAlumno {
            Progreso.compartido.registrarVictoria(nivel: nivel)
        }
        guardar()
        return true
    }

    func deshacer() {
        guard !pensando, !partida.jugadas.isEmpty else { return }
        aviso = nil; fin = nil; flechas = []; marcas = [:]; vista = nil
        partida.resultadoForzado = nil
        partida.jugadas.removeLast()
        if !turnoAlumno, !partida.jugadas.isEmpty { partida.jugadas.removeLast() }
        Task {
            await evaluar()
            if !turnoAlumno { await jugarMotor() }
        }
    }

    func abandonar() {
        guard fin == nil else { return }
        partida.resultadoForzado = colorAlumno == .white ? "0-1" : "1-0"
        fin = String(localized: "Has abandonado.")
        guardar()
    }

    private func guardar() {
        Archivo.compartido.guardar(partida, titulo: String(localized: "Contra Stockfish · nivel \(nivel)"), colorAlumno: colorAlumno.codigo)
    }

    // MARK: Profesor

    func pista() {
        let t = tableroActual
        Task {
            if analisis.isEmpty { await evaluar() }
            await profesor.pedir(String(localized: "Dame una pista"), peticion: Profesor.pista(t, analisis: analisis))
        }
    }

    func mostrarMejor() {
        Task {
            if analisis.isEmpty { await evaluar() }
            if let m = analisis.first?.mejor { flechas = [Flecha(m, color: .green)] }
        }
    }

    func explicarAviso() {
        guard let a = aviso else { return }
        let san = a.antes.san(de: a.uci).map { Notacion.mostrar($0) } ?? a.uci
        Task {
            await profesor.pedir(String(localized: "¿Por qué \(san) es mala?"), peticion: Profesor.explicarJugada(
                antes: a.antes, uci: a.uci, evalAntes: a.evalAntes, evalDespues: a.evalDespues,
                calidad: a.texto, deAlumno: true))
        }
    }

    /// Explica la jugada que se está viendo (o la última).
    func explicarJugada() {
        let n = vista ?? partida.jugadas.count
        guard n > 0 else { return }
        let antes = partida.tablero(tras: n - 1)
        let uci = partida.jugadas[n - 1]
        var despues = antes
        despues.jugar(uci)
        let deAlumno = antes.turno == colorAlumno
        let san = antes.san(de: uci).map { Notacion.mostrar($0) } ?? uci
        Task {
            let ea = await Motor.compartido.analizar(fen: antes.fen, profundidad: 15, tiempoMs: 600, multipv: 3)
            var ed: [Evaluacion] = []
            if !despues.terminada { ed = await Motor.compartido.analizar(fen: despues.fen, profundidad: 15, tiempoMs: 600) }
            await profesor.pedir(String(localized: "Explícame \(san)"), peticion: Profesor.explicarJugada(
                antes: antes, uci: uci, evalAntes: ea, evalDespues: ed, calidad: nil, deAlumno: deAlumno))
        }
    }
}

struct JugarView: View {
    @State private var modelo = ModeloJuego()
    @State private var configurando = false
    @State private var confirmarAbandono = false
    @AppStorage("juego.mostrarEvaluacion") private var mostrarEvaluacion = false
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        NavigationStack {
            Group {
                if modelo.empezada {
                    partida
                } else {
                    ConfiguracionPartidaView { color, nivel, aprendizaje in
                        Task { await modelo.empezar(color: color, nivel: nivel, aprendizaje: aprendizaje) }
                    }
                }
            }
            .navigationTitle("Jugar")
            .task {
                // `-empezarPrueba YES` al lanzar empieza una partida directamente (pruebas en el simulador).
                if UserDefaults.standard.bool(forKey: "empezarPrueba"), !modelo.empezada {
                    await modelo.empezar(color: .white, nivel: 3, aprendizaje: true)
                    if let j = UserDefaults.standard.string(forKey: "jugadasPrueba") {
                        modelo.partida.jugadas = j.split(whereSeparator: { $0 == " " || $0 == "_" }).map(String.init)
                    }
                    // `-moverPrueba d1g4`: el alumno hace esa jugada (para ver el aviso del tutor).
                    if let m = UserDefaults.standard.string(forKey: "moverPrueba") {
                        await modelo.evaluar()
                        modelo.moverAlumno(m)
                    }
                    if UserDefaults.standard.bool(forKey: "mensajePrueba") {
                        modelo.profesor.mensajes.append(MensajeIA(rol: .usuario, texto: String(localized: "¿Cuál es el plan aquí?")))
                        try? await Task.sleep(for: .seconds(1))
                        modelo.profesor.mensajes.append(MensajeIA(rol: .asistente, texto: Notacion.jugadasEnTexto(String(localized: "Tienes una posición cómoda: tus piezas están desarrolladas y el alfil de c4 apunta a **f7**, el punto débil de las negras. El plan natural es enrocar (O-O), jugar d3 para sostener el centro y llevar la torre a e1. Ojo: si juegas Ng5 demasiado pronto, las negras responden d5 y el ataque se queda en nada."))))
                    }
                }
            }
            #if !os(macOS) && !os(tvOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if modelo.empezada {
                    ToolbarItem(placement: .primaryAction) {
                        Button { configurando = true } label: { Label("Nueva partida", systemImage: "plus") }
                    }
                }
            }
            #if os(tvOS)
            .fullScreenCover(isPresented: $configurando) { hojaNuevaPartida }
            #else
            .sheet(isPresented: $configurando) { hojaNuevaPartida }
            #endif
        }
    }

    private var hojaNuevaPartida: some View {
                NavigationStack {
                    ConfiguracionPartidaView { color, nivel, aprendizaje in
                        configurando = false
                        Task { await modelo.empezar(color: color, nivel: nivel, aprendizaje: aprendizaje) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { configurando = false } }
                    }
                }
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 460)
                #endif
                #if os(tvOS)
                // A pantalla completa en la tele el fondo es transparente: se veía el tablero detrás.
                .background(LinearGradient(colors: [Color(white: 0.10), Color(white: 0.04)],
                                           startPoint: .top, endPoint: .bottom).ignoresSafeArea())
                #endif
    }

    private var partida: some View {
        DisposicionTablero(foco: modelo.aviso != nil ? "aviso" : modelo.fin != nil ? "final" : nil) {
            HStack(spacing: 6) {
                if mostrarEvaluacion {
                    BarraEvaluacion(evaluacion: modelo.evaluacion, blancasAbajo: modelo.colorAlumno == .white)
                }
                TableroView(
                    tablero: modelo.tablero,
                    blancasAbajo: modelo.colorAlumno == .white,
                    ultima: ultimaJugada,
                    flechas: modelo.vista == nil ? modelo.flechas : [],
                    interactivo: modelo.vista == nil && modelo.fin == nil && modelo.aviso == nil && !modelo.pensando,
                    colorJugable: modelo.colorAlumno,
                    marcas: modelo.vista == nil ? modelo.marcas : [:]
                ) { modelo.moverAlumno($0) }
            }
        } panel: {
            panel
        }
    }

    private var ultimaJugada: String? {
        let n = modelo.vista ?? modelo.partida.jugadas.count
        return n > 0 ? modelo.partida.jugadas[n - 1] : nil
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: max(10, Espacio.botones)) {
            HStack {
                if modelo.pensando {
                    ProgressView()
                    Text("Stockfish está pensando…").foregroundStyle(.secondary)
                } else if modelo.fin != nil {
                    Text("Partida terminada").foregroundStyle(.secondary)
                } else {
                    Text(modelo.turnoAlumno ? String(localized: "Te toca mover") : String(localized: "Turno de Stockfish")).foregroundStyle(.secondary)
                }
                Spacer()
                if mostrarEvaluacion, let e = modelo.evaluacion { EtiquetaEvaluacion(evaluacion: e) }
            }
            .font(.callout)

            if modelo.vista == nil, let f = modelo.fin {
                bannerFinal(f).id("final")
            }

            if let a = modelo.aviso {
                bannerAviso(a).id("aviso")
            }

            HStack {
                NavegacionView(total: modelo.partida.jugadas.count, seleccion: $modelo.vista)
                Spacer()
                Menu {
                    Button { modelo.pista() } label: { Label("Pista del profesor", systemImage: "lightbulb") }
                    Button { modelo.mostrarMejor() } label: { Label("Ver la mejor jugada", systemImage: "arrow.up.right") }
                    Button { modelo.explicarJugada() } label: { Label("Explicar la jugada", systemImage: "questionmark.bubble") }
                        .disabled(modelo.partida.jugadas.isEmpty)
                    Divider()
                    Button { modelo.deshacer() } label: { Label("Deshacer", systemImage: "arrow.uturn.backward") }
                        .disabled(modelo.partida.jugadas.isEmpty || modelo.pensando)
                    Toggle("Mostrar evaluación", isOn: $mostrarEvaluacion)
                    Divider()
                    #if os(tvOS)
                    Button { configurando = true } label: { Label("Nueva partida", systemImage: "plus") }
                    #endif
                    Button(role: .destructive) { confirmarAbandono = true } label: { Label("Abandonar", systemImage: "flag") }
                        .disabled(modelo.fin != nil)
                } label: {
                    Label("Opciones", systemImage: "ellipsis.circle")
                }
                .fixedSize()
            }
            .seccionDeFoco()   // en la tele se llega a Opciones o a las flechas subiendo desde cualquier botón

            HStack(alignment: .top, spacing: 12) {
                ListaJugadasView(sanes: modelo.partida.sanes, fen: modelo.partida.fenInicial, seleccion: $modelo.vista)
                    .frame(minWidth: ListaJugadasView.ancho.min, maxWidth: ListaJugadasView.ancho.max, maxHeight: ListaJugadasView.alto)
                VStack(alignment: .leading, spacing: Espacio.botones) {
                    Button { modelo.pista() } label: { Label("Pista", systemImage: "lightbulb").lineLimit(1).fixedSize() }
                        .encimaAlEnfocar()
                    Button { modelo.explicarJugada() } label: { Label("Explicar", systemImage: "questionmark.bubble").lineLimit(1).fixedSize() }
                        .disabled(modelo.partida.jugadas.isEmpty)
                        .encimaAlEnfocar()
                    if modelo.fin != nil {
                        NavigationLink {
                            AnalisisPartidaView(partida: modelo.partida, colorAlumno: modelo.colorAlumno)
                        } label: { Label("Analizar", systemImage: "chart.xyaxis.line") }
                    }
                }
                .buttonStyle(.bordered)
            }
            .seccionDeFoco()

            ChatProfesorView(conversacion: modelo.profesor) {
                Profesor.contexto(modelo.tablero, analisis: modelo.vista == nil ? modelo.analisis : [])
            }
            .frame(minHeight: 200)
        }
        .confirmationDialog("¿Abandonar la partida?", isPresented: $confirmarAbandono, titleVisibility: .visible) {
            Button("Abandonar", role: .destructive) { modelo.abandonar() }
        }
    }

    // MARK: Paneles al estilo Duolingo

    private func bannerAviso(_ a: ModeloJuego.Aviso) -> some View {
        let tono: TonoDuo = a.grave ? .fallo : .aviso
        let despues: EstadoTablero = { var d = a.antes; d.jugar(a.uci); return d }()
        return BannerDuo(tono: tono, titulo: a.grave ? String(localized: "¡Error grave!") : String(localized: "Había algo mejor")) {
            VStack(alignment: .leading, spacing: 12) {
                FilaFichas(etiqueta: String(localized: "Has jugado"), fichas: [a.antes.ficha(a.uci)], color: tono.principal,
                           etiquetaColor: tono.texto(esquema))
                if let am = a.amenaza {
                    FilaFichas(etiqueta: String(localized: "Amenaza del rival · flecha roja"), fichas: [despues.ficha(am)], color: Duo.rojo,
                               etiquetaColor: tono.texto(esquema))
                }
                if !a.buenas.isEmpty {
                    FilaFichas(etiqueta: a.buenas.count == 1 ? String(localized: "Mejor jugada · flecha verde") : String(localized: "Mejores jugadas · flechas verdes"),
                               fichas: a.buenas.map { a.antes.ficha($0) }, color: Duo.verde,
                               etiquetaColor: tono.texto(esquema))
                }
            }
        } botones: {
            VStack(spacing: Espacio.duo(6)) {
                Button("Deshacer") { withAnimation(.spring(duration: 0.35)) { modelo.deshacer() } }
                    .buttonStyle(BotonDuo.principal(tono)).encimaAlEnfocar()
                HStack(spacing: Espacio.duo(10)) {
                    Button("¿Por qué?") { modelo.explicarAviso() }
                        .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                    Button("Seguir así") { withAnimation(.spring(duration: 0.35)) { modelo.seguirTrasAviso() } }
                        .buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                }
            }
        }
    }

    private func bannerFinal(_ f: String) -> some View {
        let r = modelo.partida.resultado
        let gana = (r == "1-0" && modelo.colorAlumno == .white) || (r == "0-1" && modelo.colorAlumno == .black)
        let tablas = r == "1/2-1/2"
        let tono: TonoDuo = gana ? .acierto : tablas ? .aviso : .fallo
        return BannerDuo(tono: tono, titulo: gana ? String(localized: "¡Has ganado!") : tablas ? String(localized: "Tablas") : String(localized: "Has perdido")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(f).font(.system(.headline, design: .rounded)).foregroundStyle(tono.texto(esquema))
                if let e = modelo.tableroActual.explicacionFinal {
                    Text(e.texto).font(.callout)
                }
            }
        } botones: {
            VStack(spacing: Espacio.duo(6)) {
                Button("Nueva partida") { configurando = true }
                    .buttonStyle(BotonDuo.principal(.acierto)).encimaAlEnfocar()
                NavigationLink {
                    AnalisisPartidaView(partida: modelo.partida, colorAlumno: modelo.colorAlumno)
                } label: { Text("Analizar la partida") }
                .buttonStyle(BotonDuo.principal(.info)).encimaAlEnfocar()
            }
        }
    }
}

struct ConfiguracionPartidaView: View {
    var empezar: (Piece.Color, Int, Bool) -> Void

    @AppStorage("juego.nivel") private var nivel = 3
    /// Cada partida nueva empieza con «Al azar» (se puede cambiar antes de empezar).
    @State private var color = "?"
    @AppStorage("juego.aprendizaje") private var aprendizaje = true
    @AppStorage("juego.mostrarEvaluacion") private var mostrarEvaluacion = false

    var body: some View {
        Form {
            // Empezar va arriba: se puede jugar sin pasar por las opciones.
            Section {
                Button {
                    let c: Piece.Color = color == "w" ? .white : color == "b" ? .black : (Bool.random() ? .white : .black)
                    empezar(c, nivel, aprendizaje)
                } label: {
                    Label("Empezar partida", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Duo.verde)
            }
            Section("Tu color") {
                Picker("Color", selection: $color) {
                    Text("Blancas").tag("w")
                    Text("Negras").tag("b")
                    Text("Al azar").tag("?")
                }
                .pickerStyle(.segmented)
            }
            Section {
                SelectorOpciones(titulo: String(localized: "Nivel"), seleccion: $nivel,
                         opciones: (1...10).map { ($0, "\($0). \(NivelMotor.nombres[$0] ?? "")") })
                let victorias = Progreso.compartido.victoriasPorNivel["\(nivel)"] ?? 0
                if victorias > 0 { Text(victorias == 1 ? String(localized: "Le has ganado 1 vez a este nivel.") : String(localized: "Le has ganado \(victorias) veces a este nivel.")).font(.caption).foregroundStyle(.secondary) }
            } header: { Text("Rival: Stockfish") }
            Section {
                Toggle("Modo aprendizaje", isOn: $aprendizaje)
                Toggle("Mostrar la evaluación", isOn: $mostrarEvaluacion)
            } footer: {
                Text("En modo aprendizaje, si haces una jugada mala te avisa antes de que el rival conteste y puedes deshacerla o pedir al profesor que te explique por qué.")
            }
        }
        #if os(tvOS)
        .frame(maxWidth: 1100)
        #endif
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle("Nueva partida")
    }
}
