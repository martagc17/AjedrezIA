import SwiftUI
import ChessKit

@MainActor
@Observable
final class ModeloProblema {
    enum Estado { case cargando, resolviendo, resuelto, fallado }

    var problema: Problema?
    var tablero = EstadoTablero()
    var paso = 0
    var estado: Estado = .cargando
    var mensaje = ""
    var falloRegistrado = false
    var ultima: String?
    var flechas: [Flecha] = []
    var marcas: [Square: Color] = [:]
    var tema: String?
    var colorAlumno: Piece.Color = .white
    var cambioElo: Int?
    let profesor = ConversacionProfesor()

    private var jugadas: [String] { problema?.jugadas ?? [] }

    func siguiente() {
        profesor.limpiar()
        flechas = []; marcas = [:]; mensaje = ""; cambioElo = nil
        falloRegistrado = false
        guard let p = Progreso.compartido.siguienteProblema(tema: tema) else {
            mensaje = String(localized: "No hay problemas con este tema.")
            return
        }
        problema = p
        tablero = EstadoTablero(fen: p.fen)
        colorAlumno = tablero.turno.opposite
        ultima = nil
        paso = 0
        estado = .cargando
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard problema?.id == p.id else { return }
            jugarRival()
            estado = .resolviendo
            mensaje = colorAlumno.juegan + " " + String(localized: "Encuentra la mejor jugada.")
        }
    }

    private func jugarRival() {
        guard paso < jugadas.count else { return }
        let u = jugadas[paso]
        tablero.jugar(u)
        ultima = u
        paso += 1
    }

    func mover(_ uci: String) {
        guard estado == .resolviendo || estado == .fallado, paso < jugadas.count, let p = problema else { return }
        marcas = [:]; flechas = []
        let esperado = jugadas[paso]
        var copia = tablero
        copia.jugar(uci)
        let esUltima = paso == jugadas.count - 1
        var correcta = uci == esperado
        if !correcta, esUltima, case .checkmate = copia.estado { correcta = true }   // cualquier mate vale
        if correcta {
            tablero = copia
            ultima = uci
            paso += 1
            if paso >= jugadas.count {
                if !falloRegistrado { registrar(p, acierto: true) }
                estado = .resuelto
                mensaje = falloRegistrado ? String(localized: "¡Resuelto! (con algún fallo)") : String(localized: "¡Correcto! Problema resuelto.")
            } else {
                mensaje = String(localized: "¡Bien! Sigue…")
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    jugarRival()
                }
            }
        } else {
            if let partes = UCI.partes(uci) { marcas = [partes.hasta: .red] }
            if !falloRegistrado {
                falloRegistrado = true
                registrar(p, acierto: false)
            }
            estado = .fallado
            mensaje = String(localized: "No es eso. Prueba otra vez o mira la solución.")
        }
    }

    private func registrar(_ p: Problema, acierto: Bool) {
        let antes = Progreso.compartido.eloProblemas
        Progreso.compartido.registrarProblema(p, acierto: acierto)
        cambioElo = Int((Progreso.compartido.eloProblemas - antes).rounded())
    }

    func verSolucion() {
        guard let p = problema else { return }
        if !falloRegistrado { falloRegistrado = true; registrar(p, acierto: false) }
        estado = .fallado
        Task {
            while paso < jugadas.count, problema?.id == p.id {
                let u = jugadas[paso]
                flechas = [Flecha(u, color: .blue)]
                try? await Task.sleep(for: .milliseconds(700))
                tablero.jugar(u)
                ultima = u
                paso += 1
            }
            flechas = []
            estado = .resuelto
            mensaje = String(localized: "Esta era la solución.")
        }
    }

    func pista() {
        guard let p = problema else { return }
        let t = tablero
        let resto = Array(jugadas.dropFirst(paso))
        Task { await profesor.pedir(String(localized: "Dame una pista"), peticion: Profesor.pistaProblema(t, solucion: resto, temas: p.temasEnEspanol)) }
    }

    func explicar() {
        guard let p = problema else { return }
        var inicio = EstadoTablero(fen: p.fen)
        inicio.jugar(jugadas[0])
        let solucion = Array(jugadas.dropFirst())
        Task { await profesor.pedir(String(localized: "Explícame la solución"), peticion: Profesor.explicarProblema(inicio, solucion: solucion, temas: p.temasEnEspanol)) }
    }
}

struct ProblemasView: View {
    @State private var modelo = ModeloProblema()
    @Environment(\.colorScheme) private var esquema
    private var progreso: Progreso { Progreso.compartido }

    var body: some View {
        DisposicionTablero(foco: modelo.estado == .resuelto ? "resuelto" : modelo.estado == .fallado ? "fallado" : nil) {
            TableroView(tablero: modelo.tablero, blancasAbajo: modelo.colorAlumno == .white, ultima: modelo.ultima,
                        flechas: modelo.flechas, interactivo: modelo.estado == .resolviendo || modelo.estado == .fallado,
                        colorJugable: modelo.colorAlumno, marcas: modelo.marcas) { modelo.mover($0) }
        } panel: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 18) {
                    dato(String(localized: "Tu nivel"), "\(Int(progreso.eloProblemas))", extra: modelo.cambioElo.map { $0 >= 0 ? "+\($0)" : "\($0)" })
                    dato(String(localized: "Racha"), "\(progreso.rachaProblemas)")
                    dato(String(localized: "Resueltos"), "\(progreso.problemasResueltos)")
                    if let p = modelo.problema, modelo.estado == .resuelto || modelo.estado == .fallado {
                        dato(String(localized: "Problema"), "\(p.r)")
                    }
                }
                SelectorOpciones(titulo: String(localized: "Tema"), seleccion: $modelo.tema,
                         opciones: [(String?.none, String(localized: "Todos los temas"))] + Temas.filtros.map { (String?.some($0), Temas.nombres[$0] ?? $0) })
                .onChange(of: modelo.tema) { modelo.siguiente() }

                switch modelo.estado {
                case .resuelto:
                    BannerDuo(tono: .acierto, titulo: modelo.falloRegistrado ? String(localized: "¡Resuelto!") : String(localized: "¡Correcto!")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(modelo.falloRegistrado ? String(localized: "Lo has sacado, aunque con algún fallo.") : String(localized: "Problema resuelto a la primera."))
                                .font(.callout)
                            if let p = modelo.problema {
                                EtiquetaDuo(texto: p.temasEnEspanol.joined(separator: " · "), color: TonoDuo.acierto.texto(esquema))
                            }
                        }
                    } botones: {
                        VStack(spacing: Espacio.duo(6)) {
                            Button("Siguiente") { withAnimation(.spring(duration: 0.35)) { modelo.siguiente() } }
                                .buttonStyle(BotonDuo.principal(.acierto)).encimaAlEnfocar()
                            Button("Explícamelo") { modelo.explicar() }
                                .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                        }
                    }
                case .fallado:
                    BannerDuo(tono: .fallo, titulo: String(localized: "No es eso")) {
                        Text("Puedes probar otra jugada, pedir una pista o ver la solución.").font(.callout)
                    } botones: {
                        VStack(spacing: Espacio.duo(6)) {
                            Button("Ver la solución") { modelo.verSolucion() }
                                .buttonStyle(BotonDuo.principal(.fallo)).encimaAlEnfocar()
                            HStack(spacing: Espacio.duo(10)) {
                                Button("Pista") { modelo.pista() }
                                    .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                                Button("Saltar") { withAnimation(.spring(duration: 0.35)) { modelo.siguiente() } }
                                    .buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                            }
                        }
                    }
                default:
                    Tarjeta(color: .gray) {
                        Text(modelo.mensaje.isEmpty ? String(localized: "Preparando el problema…") : modelo.mensaje).font(.headline)
                    }
                    HStack(spacing: Espacio.duo(10)) {
                        Button("Pista") { modelo.pista() }
                            .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                        Button("Solución") { modelo.verSolucion() }
                            .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                        Button("Saltar") { modelo.siguiente() }
                            .buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                    }
                }

                Color.clear.frame(height: 1)
                    .id(modelo.estado == .resuelto ? "resuelto" : "fallado")

                ChatProfesorView(conversacion: modelo.profesor, contexto: { Profesor.contexto(modelo.tablero) },
                                 permitirPreguntas: modelo.estado == .resuelto)
                    .frame(minHeight: 160)
            }
        }
        .navigationTitle("Problemas")
        .onAppear { if modelo.problema == nil { modelo.siguiente() } }
    }

    private var color: Color {
        switch modelo.estado {
        case .resuelto: .green
        case .fallado: .red
        default: .gray
        }
    }

    private func dato(_ titulo: String, _ valor: String, extra: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valor).font(.title3.bold().monospacedDigit())
                if let extra { Text(extra).font(.caption.bold()).foregroundStyle(extra.hasPrefix("-") ? .red : .green) }
            }
        }
    }
}
