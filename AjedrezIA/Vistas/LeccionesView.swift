import SwiftUI
import ChessKit

struct LeccionesView: View {
    private var progreso: Progreso { Progreso.compartido }

    var body: some View {
        List {
            ForEach(NivelLeccion.allCases) { nivel in
                let lecciones = Biblioteca.lecciones.filter { $0.nivel == nivel.rawValue }
                if !lecciones.isEmpty {
                    Section {
                        ForEach(lecciones) { l in
                            NavigationLink { LeccionView(leccion: l) } label: {
                                HStack {
                                    Image(systemName: progreso.leccionesHechas.contains(l.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(progreso.leccionesHechas.contains(l.id) ? .green : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(l.titulo)
                                        Text(l.resumen).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        Label(nivel.nombre, systemImage: nivel.icono)
                    }
                }
            }
        }
        .navigationTitle("Lecciones")
    }
}

@MainActor
@Observable
final class ModeloLeccion {
    let leccion: Leccion
    var indicePaso = -1          // -1 = introducción
    var tablero = EstadoTablero()
    var avance = 0               // jugadas de la solución ya hechas
    var completado = false
    var mensaje = ""
    var ultima: String?
    var marcas: [Square: Color] = [:]
    var mostrarFlechas = false
    let profesor = ConversacionProfesor()

    init(leccion: Leccion) { self.leccion = leccion }

    var paso: PasoLeccion? { indicePaso >= 0 && indicePaso < leccion.pasos.count ? leccion.pasos[indicePaso] : nil }
    var ultimoPaso: Bool { indicePaso >= leccion.pasos.count - 1 }
    var colorAlumno: Piece.Color { EstadoTablero(fen: paso?.fen ?? fenEstandar).turno }
    var esEjercicio: Bool { paso?.solucion != nil || paso?.mate == true }

    func ir(a i: Int) {
        indicePaso = i
        avance = 0
        ultima = nil
        marcas = [:]
        mostrarFlechas = false
        profesor.limpiar()
        if let p = paso {
            tablero = EstadoTablero(fen: p.fen)
            completado = !esEjercicio
            mensaje = esEjercicio ? (tablero.turno == .white ? String(localized: "Te toca: juegan las blancas.") : String(localized: "Te toca: juegan las negras.")) : ""
        }
        if i >= leccion.pasos.count - 1, !esEjercicio { Progreso.compartido.completarLeccion(leccion.id) }
    }

    func mover(_ uci: String) {
        guard let p = paso, !completado else { return }
        var copia = tablero
        copia.jugar(uci)
        var correcta = false
        if p.mate == true, case .checkmate = copia.estado { correcta = true }
        if let s = p.solucion, avance < s.count {
            if uci == s[avance] { correcta = true }
            if avance == 0, p.alternativas?.contains(uci) == true { correcta = true }
        }
        marcas = [:]
        if correcta {
            tablero = copia
            ultima = uci
            avance += 1
            let s = p.solucion ?? []
            if p.mate == true || avance >= s.count || (p.alternativas?.contains(uci) == true && avance == 1 && s.count <= 1) {
                terminarPaso()
            } else {
                mensaje = String(localized: "¡Bien! Sigue…")
                let respuesta = s[avance]
                Task {
                    try? await Task.sleep(for: .milliseconds(550))
                    tablero.jugar(respuesta)
                    ultima = respuesta
                    avance += 1
                    if avance >= s.count { terminarPaso() } else { mensaje = String(localized: "Tu turno otra vez.") }
                }
            }
        } else {
            if let partes = UCI.partes(uci) { marcas = [partes.hasta: .red] }
            mensaje = String(localized: "Esa no es. Inténtalo de nuevo (puedes pedir una pista).")
        }
    }

    private func terminarPaso() {
        completado = true
        mensaje = String(localized: "¡Correcto!")
        if ultimoPaso { Progreso.compartido.completarLeccion(leccion.id) }
    }

    func reiniciarPaso() { ir(a: indicePaso) }
}

struct LeccionView: View {
    @State private var modelo: ModeloLeccion

    init(leccion: Leccion) { _modelo = State(initialValue: ModeloLeccion(leccion: leccion)) }

    var body: some View {
        Group {
            if modelo.indicePaso < 0 {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(modelo.leccion.titulo).font(.largeTitle.bold())
                        Figuras.texto(markdown(modelo.leccion.intro)).font(.body)
                        Button { modelo.ir(a: 0) } label: { Label("Empezar", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: 700, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            } else {
                ejercicio
            }
        }
        .navigationTitle(modelo.leccion.titulo)
    }

    private var ejercicio: some View {
        DisposicionTablero {
            TableroView(tablero: modelo.tablero, blancasAbajo: modelo.colorAlumno == .white, ultima: modelo.ultima,
                        flechas: modelo.mostrarFlechas ? (modelo.paso?.flechas ?? []).map { Flecha($0, color: .blue) } : [],
                        interactivo: modelo.esEjercicio && !modelo.completado, colorJugable: modelo.colorAlumno,
                        marcas: modelo.marcas) { modelo.mover($0) }
        } panel: {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paso \(modelo.indicePaso + 1) de \(modelo.leccion.pasos.count)").font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(modelo.indicePaso + 1), total: Double(modelo.leccion.pasos.count))
                if let p = modelo.paso {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Figuras.texto(markdown(p.texto))
                            if !modelo.mensaje.isEmpty {
                                Text(modelo.mensaje).bold().foregroundStyle(modelo.completado ? .green : (modelo.marcas.isEmpty ? .primary : .red))
                            }
                            if modelo.completado, modelo.esEjercicio {
                                Tarjeta(color: .green) { Figuras.texto(markdown(p.explicacion)) }
                            } else if !modelo.esEjercicio, !p.explicacion.isEmpty {
                                Tarjeta { Figuras.texto(markdown(p.explicacion)) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                }
                VStack(alignment: .leading, spacing: Espacio.botones) {
                HStack {
                    Button { modelo.ir(a: modelo.indicePaso - 1) } label: { Image(systemName: "chevron.backward") }
                        .disabled(modelo.indicePaso <= 0)
                        .atenuado(modelo.indicePaso <= 0)
                    if modelo.esEjercicio && !modelo.completado {
                        if !(modelo.paso?.flechas ?? []).isEmpty {
                            Button { modelo.mostrarFlechas = true } label: { Label("Ayuda", systemImage: "arrow.up.right") }
                        }
                        Button {
                            if let p = modelo.paso {
                                Task { await modelo.profesor.pedir(String(localized: "Dame una pista"), peticion: Profesor.ideaLeccion(modelo.leccion, paso: p, t: modelo.tablero) + "\nEl alumno pide una pista. No le digas la jugada; oriéntale en 1 o 2 frases.") }
                            }
                        } label: { Label("Pista", systemImage: "lightbulb") }
                    }
                    if modelo.esEjercicio { Button { modelo.reiniciarPaso() } label: { Image(systemName: "arrow.counterclockwise") } }
                    Spacer()
                    if modelo.completado, !modelo.ultimoPaso {
                        Button { modelo.ir(a: modelo.indicePaso + 1) } label: {
                            Label("Siguiente", systemImage: "arrow.right").lineLimit(1).fixedSize()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .seccionDeFoco()
                // Al acabar la lección, fila propia: en la tele no cabía al lado de las flechas
                // y el botón se estrechaba hasta partir «Siguiente lección» letra a letra.
                if modelo.completado, modelo.ultimoPaso {
                    HStack(spacing: 16) {
                        Label("Lección terminada", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green).bold()
                            .lineLimit(1).fixedSize()
                        Spacer()
                        if let siguiente = siguienteLeccion {
                            Button { abrir(siguiente) } label: {
                                Label("Siguiente lección", systemImage: "arrow.right").lineLimit(1).fixedSize()
                            }
                            .buttonStyle(.borderedProminent)
                            .help(siguiente.titulo)
                        }
                    }
                    .seccionDeFoco()
                }
                }
                .buttonStyle(.bordered)
                ChatProfesorView(conversacion: modelo.profesor, contexto: {
                    guard let p = modelo.paso else { return "" }
                    return Profesor.ideaLeccion(modelo.leccion, paso: p, t: modelo.tablero)
                }, sugerencias: [String(localized: "¿Por qué es así?"), String(localized: "Explícamelo de otra forma"), String(localized: "¿Cuándo se usa esto?")])
                .frame(minHeight: 150)
            }
        }
    }

    /// La lección que va después en la lista (en el mismo orden que la pantalla de lecciones).
    private var siguienteLeccion: Leccion? {
        let todas = Biblioteca.lecciones
        guard let i = todas.firstIndex(where: { $0.id == modelo.leccion.id }), i + 1 < todas.count else { return nil }
        return todas[i + 1]
    }

    /// Abre la siguiente lección en esta misma pantalla, empezando por su introducción.
    private func abrir(_ l: Leccion) {
        modelo = ModeloLeccion(leccion: l)
    }

    private func markdown(_ s: String) -> AttributedString {
        let s = Notacion.jugadasEnTexto(s)
        return (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
