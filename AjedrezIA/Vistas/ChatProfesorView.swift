import SwiftUI

/// Panel de conversación con el profesor (la IA elegida en Ajustes).
struct ChatProfesorView: View {
    let conversacion: ConversacionProfesor
    /// Contexto de la posición en el momento de preguntar.
    var contexto: () -> String = { "" }
    var sugerencias: [String] = [String(localized: "¿Cuál es el plan aquí?"), String(localized: "¿Qué amenaza mi rival?"), String(localized: "¿Qué piezas están mal colocadas?")]
    var permitirPreguntas = true

    @State private var texto = ""
    @AppStorage(ProveedorIA.claveActual) private var proveedorGuardado = ""
    @AppStorage(Llavero.claveRevision) private var revision = 0
    @Environment(\.desplazarPanel) private var desplazar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Profesor", systemImage: "graduationcap.fill").font(.headline)
                Spacer()
                Text(ProveedorIA.actual.nombre).font(.caption).foregroundStyle(.secondary)
                if !conversacion.mensajes.isEmpty {
                    Button { conversacion.limpiar() } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                }
            }
            if !ProveedorIA.actual.configurado {
                Text("Configura un proveedor de IA en Ajustes para que el profesor pueda contestar.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            // Sin ScrollView propio: va dentro del panel desplazable del tablero (un ScrollView
            // dentro de otro se encogía y el texto quedaba debajo de los botones).
            VStack(alignment: .leading, spacing: 10) {
                ForEach(conversacion.mensajes) { m in
                    BurbujaView(mensaje: m).id("msg-\(m.id)")
                }
                if conversacion.pensando {
                    HStack(spacing: 8) { ProgressView(); Text("Pensando…").foregroundStyle(.secondary) }
                        .id("pensando")
                }
                if let e = conversacion.error {
                    Text(e).font(.callout).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: conversacion.mensajes.count) {
                guard let m = conversacion.mensajes.last else { return }
                // La respuesta se enseña desde el principio; la pregunta, entera.
                desplazar("msg-\(m.id)", m.rol == .asistente ? .top : .bottom)
            }
            .onChange(of: conversacion.pensando) {
                if conversacion.pensando { desplazar("pensando", .bottom) }
            }
            if permitirPreguntas {
                if conversacion.mensajes.isEmpty {
                    // Fijas, de dos en dos (sin desplazamiento lateral, que en la tele daba problemas).
                    VStack(alignment: .leading, spacing: Espacio.duo(8)) {
                        ForEach(Array(stride(from: 0, to: sugerencias.count, by: 2)), id: \.self) { i in
                            HStack(spacing: Espacio.duo(8)) {
                                ForEach(sugerencias[i..<min(i + 2, sugerencias.count)], id: \.self) { s in
                                    Button { enviar(s) } label: {
                                        Text(s)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                    .encimaAlEnfocar()
                                }
                            }
                        }
                    }
                }
                HStack {
                    TextField("Pregunta al profesor…", text: $texto)
                        #if !os(tvOS)
                        .textFieldStyle(.roundedBorder)
                        #endif
                        .onSubmit { enviar(texto) }
                    Button { enviar(texto) } label: { Image(systemName: "paperplane.fill") }
                        .disabled(texto.trimmingCharacters(in: .whitespaces).isEmpty || conversacion.pensando)
                }
            }
        }
        .id(revision)
        .alert("¿Enviar datos a \(conversacion.pidePermiso?.empresa ?? "")?",
               isPresented: Binding(get: { conversacion.pidePermiso != nil },
                                    set: { _ in })) {  // lo cierran los botones
            Button("Permitir") { Task { await conversacion.permitir() } }
            Button("No permitir", role: .cancel) { conversacion.denegar() }
        } message: {
            Text(conversacion.pidePermiso?.textoPermiso ?? "")
        }
    }

    private func enviar(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !conversacion.pensando else { return }
        texto = ""
        let ctx = contexto()
        Task { await conversacion.preguntar(t, contexto: ctx) }
    }
}

struct BurbujaView: View {
    let mensaje: MensajeIA

    var body: some View {
        HStack {
            if mensaje.rol == .usuario { Spacer(minLength: 40) }
            #if os(tvOS)
            // En la tele el texto se recorre con el mando: cada párrafo se puede enfocar, así se baja
            // y se sube por la respuesta (sin nada enfocable en medio, desde el final no se podía subir).
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(Self.trozos(mensaje.texto).enumerated()), id: \.offset) { _, t in
                    ParrafoEnfocable(texto: Self.formatear(t))
                }
            }
            .padding(10)
            .background(fondo, in: RoundedRectangle(cornerRadius: 12))
            #else
            Figuras.texto(Self.formatear(mensaje.texto))
                .seleccionable()
                .padding(10)
                .background(fondo, in: RoundedRectangle(cornerRadius: 12))
            #endif
            if mensaje.rol == .asistente { Spacer(minLength: 20) }
        }
    }

    private var fondo: Color {
        mensaje.rol == .usuario ? Color.accentColor.opacity(0.18) : Color.gray.opacity(0.14)
    }

    static func formatear(_ texto: String) -> AttributedString {
        (try? AttributedString(markdown: texto, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(texto)
    }

    /// Parte el texto en párrafos; los muy largos, en grupos de frases (que quepan en pantalla).
    static func trozos(_ texto: String, maximo: Int = 320) -> [String] {
        var salida: [String] = []
        for parrafo in texto.components(separatedBy: "\n") {
            let p = parrafo.trimmingCharacters(in: .whitespaces)
            if p.isEmpty { continue }
            if p.count <= maximo { salida.append(p); continue }
            var actual = ""
            p.enumerateSubstrings(in: p.startIndex..., options: .bySentences) { frase, _, _, _ in
                guard let frase else { return }
                if !actual.isEmpty, actual.count + frase.count > maximo {
                    salida.append(actual.trimmingCharacters(in: .whitespaces)); actual = ""
                }
                actual += frase
            }
            if !actual.trimmingCharacters(in: .whitespaces).isEmpty { salida.append(actual.trimmingCharacters(in: .whitespaces)) }
        }
        return salida.isEmpty ? [texto] : salida
    }
}

#if os(tvOS)
/// Párrafo que recibe el foco del mando y se resalta al tenerlo.
private struct ParrafoEnfocable: View {
    let texto: AttributedString
    @FocusState private var enfocado: Bool

    var body: some View {
        Figuras.texto(texto)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(enfocado ? 0.16 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(enfocado ? 0.9 : 0), lineWidth: 3))
            .focusable()
            .focused($enfocado)
            .animation(.easeOut(duration: 0.15), value: enfocado)
    }
}
#endif

extension View {
    /// La selección de texto no existe en tvOS.
    @ViewBuilder
    func seleccionable() -> some View {
        #if os(tvOS)
        self
        #else
        self.textSelection(.enabled)
        #endif
    }
}
