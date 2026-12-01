import SwiftUI
import ChessKit

struct AperturasView: View {
    @State private var busqueda = ""
    private var progreso: Progreso { Progreso.compartido }

    private var resultados: [AperturaLinea] {
        let b = busqueda.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard b.count >= 2 else { return [] }
        return Biblioteca.aperturas.filter {
            $0.nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(b)
                || $0.n.localizedCaseInsensitiveContains(b) || $0.eco.localizedCaseInsensitiveContains(b)
        }
        .prefix(150).map { $0 }
    }

    var body: some View {
        List {
            if !busqueda.isEmpty {
                ForEach(resultados) { fila($0) }
            } else {
                let favoritas = Biblioteca.aperturas.filter { progreso.aperturasFavoritas.contains($0.id) }
                if !favoritas.isEmpty {
                    Section("Tu repertorio") { ForEach(favoritas) { fila($0) } }
                }
                Section("Para empezar") {
                    ForEach(recomendadas) { fila($0) }
                }
                Section("Todas las aperturas") {
                    ForEach(Biblioteca.familiasAperturas) { f in
                        NavigationLink {
                            List(f.lineas) { fila($0) }.navigationTitle(f.nombre)
                        } label: {
                            HStack {
                                Text(f.nombre)
                                Spacer()
                                Text("\(f.lineas.count)").foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $busqueda, prompt: Text("Buscar apertura o código ECO"))
        .navigationTitle("Aperturas")
    }

    /// Líneas clásicas recomendadas para aprender.
    private var recomendadas: [AperturaLinea] {
        let claves = ["e2e4 e7e5 g1f3 b8c6 f1c4", "e2e4 e7e5 g1f3 b8c6 f1b5", "e2e4 c7c5", "e2e4 e7e6", "e2e4 c7c6",
                      "d2d4 d7d5 c2c4", "d2d4 g8f6 c2c4 g7g6", "d2d4 d7d5 c1f4", "c2c4", "e2e4 d7d5"]
        return claves.compactMap { c in
            Biblioteca.aperturas.filter { $0.uci == c }.first
        }
    }

    private func fila(_ a: AperturaLinea) -> some View {
        NavigationLink { EntrenadorAperturaView(apertura: a) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(a.nombre)
                    if let n = progreso.aperturasDominadas[a.id], n > 0 {
                        Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption)
                        Text("×\(n)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Figuras.texto("\(a.eco) · \(Notacion.linea(a.sanesLista, fen: fenEstandar))", .caption)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

@MainActor
@Observable
final class ModeloApertura {
    let apertura: AperturaLinea
    var colorAlumno: Piece.Color = .white
    var tablero = EstadoTablero()
    var indice = 0
    var errores = 0
    var flechas: [Flecha] = []
    var marcas: [Square: Color] = [:]
    var mensaje = ""
    var terminado = false
    var empezado = false
    let profesor = ConversacionProfesor()

    init(apertura: AperturaLinea) {
        self.apertura = apertura
        // Por defecto se practica con el bando que hace la última jugada de la línea.
        colorAlumno = apertura.jugadas.count % 2 == 1 ? .white : .black
    }

    func empezar() {
        tablero = EstadoTablero()
        indice = 0; errores = 0; flechas = []; marcas = [:]; terminado = false; empezado = true
        mensaje = colorAlumno == .white ? String(localized: "Juega la línea con las blancas.") : String(localized: "Juega la línea con las negras.")
        avanzarRival()
    }

    private func avanzarRival() {
        Task {
            while indice < apertura.jugadas.count, tablero.turno != colorAlumno {
                try? await Task.sleep(for: .milliseconds(450))
                tablero.jugar(apertura.jugadas[indice])
                indice += 1
            }
            if indice >= apertura.jugadas.count { terminar() }
        }
    }

    func mover(_ uci: String) {
        guard empezado, !terminado, indice < apertura.jugadas.count else { return }
        let esperado = apertura.jugadas[indice]
        marcas = [:]
        if uci == esperado {
            tablero.jugar(uci)
            indice += 1
            flechas = []
            mensaje = String(localized: "¡Bien!")
            avanzarRival()
            if indice >= apertura.jugadas.count { terminar() }
        } else {
            errores += 1
            if let p = UCI.partes(uci) { marcas = [p.hasta: .red] }
            let san = tablero.san(de: esperado).map { Notacion.mostrar($0) } ?? esperado
            if errores >= 2 || flechas.isEmpty == false {
                flechas = [Flecha(esperado, color: .blue)]
                mensaje = String(localized: "En esta línea se juega \(san).")
            } else {
                mensaje = String(localized: "No es la jugada de la línea. Prueba otra vez.")
                flechas = []
            }
        }
    }

    private func terminar() {
        guard !terminado else { return }
        terminado = true
        let perfecta = errores == 0
        Progreso.compartido.registrarApertura(apertura.id, perfecta: perfecta)
        mensaje = perfecta ? String(localized: "¡Línea completada sin fallos!") : errores == 1 ? String(localized: "Línea completada con 1 fallo. Repítela para memorizarla.") : String(localized: "Línea completada con \(errores) fallos. Repítela para memorizarla.")
    }
}

struct EntrenadorAperturaView: View {
    @State private var modelo: ModeloApertura
    private var progreso: Progreso { Progreso.compartido }
    /// En el Apple TV el foco empieza en «Practicar» (y vuelve a «Repetir» al acabar la línea);
    /// al bajar desde Blancas/Negras también va a «Practicar» y no al botón que caiga debajo.
    private enum Foco: Hashable { case color, practicar, ideas, favorita }
    @FocusState private var foco: Foco?

    init(apertura: AperturaLinea) { _modelo = State(initialValue: ModeloApertura(apertura: apertura)) }

    var body: some View {
        DisposicionTablero {
            TableroView(tablero: modelo.tablero, blancasAbajo: modelo.colorAlumno == .white,
                        flechas: modelo.flechas, interactivo: modelo.empezado && !modelo.terminado,
                        colorJugable: modelo.colorAlumno, marcas: modelo.marcas) { modelo.mover($0) }
        } panel: {
            VStack(alignment: .leading, spacing: 12) {
                Text(modelo.apertura.familia).font(.title2.bold())
                Text("\(modelo.apertura.eco) · \(modelo.apertura.variante)").foregroundStyle(.secondary)
                Figuras.texto(Notacion.linea(modelo.apertura.sanesLista, fen: fenEstandar), .callout).font(.callout.monospaced())
                Picker("Practicar con", selection: $modelo.colorAlumno) {
                    Text("Blancas").tag(Piece.Color.white)
                    Text("Negras").tag(Piece.Color.black)
                }
                .pickerStyle(.segmented)
                .disabled(modelo.empezado && !modelo.terminado)
                .focused($foco, equals: .color)
                if !modelo.mensaje.isEmpty {
                    Tarjeta(color: modelo.terminado ? .green : (modelo.marcas.isEmpty ? .gray : .orange)) { Figuras.texto(modelo.mensaje).bold() }
                }
                HStack {
                    Button { modelo.empezar() } label: {
                        Label(modelo.empezado ? String(localized: "Repetir") : String(localized: "Practicar"), systemImage: modelo.empezado ? "arrow.counterclockwise" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .focused($foco, equals: .practicar)
                    Button {
                        Task { await modelo.profesor.pedir(String(localized: "Explícame esta apertura"), peticion: Profesor.ideaApertura(modelo.apertura)) }
                    } label: { Label("Ideas", systemImage: "questionmark.bubble") }
                    .buttonStyle(.bordered)
                    .focused($foco, equals: .ideas)
                    Button { progreso.alternarFavorita(modelo.apertura.id) } label: {
                        Image(systemName: progreso.aperturasFavoritas.contains(modelo.apertura.id) ? "star.fill" : "star")
                    }
                    .buttonStyle(.bordered)
                    .focused($foco, equals: .favorita)
                }
                ChatProfesorView(conversacion: modelo.profesor, contexto: {
                    "Estamos practicando la apertura \(modelo.apertura.n) (\(Notacion.linea(modelo.apertura.sanesLista, fen: fenEstandar, estilo: .inglesa))).\n" + Profesor.contexto(modelo.tablero)
                }, sugerencias: [String(localized: "¿Qué plan tengo después?"), String(localized: "¿Qué trampas hay?"), String(localized: "¿Por qué se juega así?")])
                .frame(minHeight: 160)
            }
        }
        .navigationTitle(modelo.apertura.familia)
        #if os(tvOS)
        .task {
            // Se espera un momento a que la pantalla termine de aparecer; si no, tvOS pone el foco donde quiere.
            try? await Task.sleep(for: .milliseconds(400))
            foco = .practicar
        }
        .onChange(of: modelo.terminado) { _, fin in if fin { foco = .practicar } }
        .onChange(of: foco) { viejo, nuevo in
            if viejo == .color, nuevo == .ideas || nuevo == .favorita { foco = .practicar }
        }
        #endif
    }
}
