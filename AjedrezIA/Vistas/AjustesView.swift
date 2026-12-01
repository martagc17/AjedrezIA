import SwiftUI

struct AjustesView: View {
    @AppStorage(ProveedorIA.claveActual) private var proveedor = ""
    @AppStorage(EstiloNotacion.clave) private var notacion = EstiloNotacion.espanola.rawValue
    @AppStorage("tablero.tema") private var tema = TemaTablero.madera.rawValue
    @AppStorage(JuegoPiezas.clave) private var piezas = JuegoPiezas.porDefecto.rawValue
    @AppStorage("tablero.coordenadas") private var coordenadas = true
    @AppStorage(TamanoPiezas.clave) private var tamanoPiezas = TamanoPiezas.porDefecto.rawValue
    @AppStorage(ModoMandoTV.clave) private var modoMando = ModoMandoTV.porDefecto.rawValue
    @AppStorage(Llavero.claveRevision) private var revision = 0
    @State private var estadoICloud = ""
    /// `-abrirProveedor claude` al lanzar abre esa pantalla (pruebas en el simulador).
    @State private var ajustePrueba: String? = UserDefaults.standard.string(forKey: "abrirAjuste")
    @State private var proveedorPrueba: ProveedorIA? = UserDefaults.standard.string(forKey: "abrirProveedor").flatMap { ProveedorIA(rawValue: $0) }

    var body: some View {
        let _ = revision   // al cambiar una clave se vuelve a dibujar (configurado / sin configurar)
        NavigationStack {
            Form {
                Section {
                    SelectorOpciones(titulo: String(localized: "Profesor"), seleccion: Binding(
                        get: { ProveedorIA.actual.rawValue },
                        set: { proveedor = $0 }),
                             opciones: ProveedorIA.disponiblesAqui.map { ($0.rawValue, $0.nombre + ($0.configurado ? "" : " " + String(localized: "(sin configurar)"))) })
                    ForEach(ProveedorIA.disponiblesAqui) { p in
                        NavigationLink { ProveedorView(proveedor: p) } label: {
                            HStack {
                                Label(p.nombre, systemImage: p.icono)
                                Spacer()
                                Image(systemName: p.configurado ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(p.configurado ? .green : .secondary)
                            }
                        }
                    }
                } header: {
                    Text("Inteligencia artificial")
                } footer: {
                    Text("Las claves se guardan en el llavero de iCloud y en tu iCloud privado (cifradas), así que solo tienes que ponerlas en un dispositivo. \(estadoICloud)")
                }

                Section("Tablero") {
                    SelectorOpciones(titulo: String(localized: "Piezas"), seleccion: $piezas,
                             opciones: JuegoPiezas.allCases.map { ($0.rawValue, $0.nombre) })
                    SelectorOpciones(titulo: String(localized: "Tamaño de las piezas"), seleccion: $tamanoPiezas,
                             opciones: TamanoPiezas.allCases.map { ($0.rawValue, $0.nombre) })
                    SelectorOpciones(titulo: String(localized: "Colores"), seleccion: $tema,
                             opciones: TemaTablero.allCases.map { ($0.rawValue, $0.nombre) })
                    TableroView(tablero: EstadoTablero(), interactivo: false)
                        .frame(maxWidth: 320, maxHeight: 320)
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(false)
                    Toggle("Mostrar coordenadas", isOn: $coordenadas)
                    #if os(tvOS)
                    SelectorOpciones(titulo: String(localized: "Mover con el mando"), seleccion: $modoMando,
                             opciones: ModoMandoTV.allCases.map { ($0.rawValue, $0.nombre) })
                    #endif
                    SelectorOpciones(titulo: String(localized: "Notación"), seleccion: $notacion,
                             opciones: EstiloNotacion.allCases.map { ($0.rawValue, $0.nombre) })
                }

                Section("Progreso") {
                    let p = Progreso.compartido
                    LabeledContent("Nivel en problemas", value: "\(Int(p.eloProblemas))")
                    LabeledContent("Problemas resueltos", value: "\(p.problemasResueltos)")
                    LabeledContent("Mejor racha", value: "\(p.mejorRacha)")
                    LabeledContent("Lecciones terminadas", value: String(localized: "\(p.leccionesHechas.count) de \(Biblioteca.lecciones.count)"))
                }

                Section {
                    Text("Motor: Stockfish 17 (licencia GPL v3). Problemas y aperturas: Lichess (dominio público). Piezas (de Lichess): Clásicas de Colin M. L. Burnett e Imprenta de Armando Hernández Marroquín (GPL v2+); Con volumen de Maurizio Monge (MIT). Los juegos «ChatGPT» y «Gemini» los generaron esas IA para esta app.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Código fuente (GPL v3): \(Enlaces.codigo)").font(.caption).foregroundStyle(.secondary)
                    Text("Política de privacidad: \(Enlaces.privacidad)").font(.caption).foregroundStyle(.secondary)
                } header: { Text("Créditos") }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle("Ajustes")
            .navigationDestination(item: $proveedorPrueba) { ProveedorView(proveedor: $0) }
            .navigationDestination(item: $ajustePrueba) { _ in
                ListaEleccion(titulo: String(localized: "Piezas"), seleccion: $piezas, opciones: JuegoPiezas.allCases.map { ($0.rawValue, $0.nombre) })
            }
            .task {
                await SincroClaves.compartido.sincronizar()
                estadoICloud = await SincroClaves.compartido.textoEstado()
            }
        }
    }
}

struct ProveedorView: View {
    let proveedor: ProveedorIA
    @State private var clave = ""
    @State private var modelo = ""
    @State private var modelos: [String] = []
    @State private var cargando = false
    @State private var resultado: String?
    @State private var correcto = false
    @State private var permitido = false
    #if !os(tvOS)
    @Environment(\.openURL) private var abrirURL
    #endif

    var body: some View {
        Form {
            Section { Text(proveedor.detalle).foregroundStyle(.secondary) }
            if proveedor == .apple {
                Section {
                    if ServicioIA.appleDisponible {
                        Label("Disponible en este dispositivo", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Text(ServicioIA.motivoAppleNoDisponible)
                    }
                }
            } else {
                Section {
                    SecureField("Clave de API", text: $clave)
                        #if !os(macOS) && !os(tvOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    #if !os(tvOS)
                    if let url = proveedor.paginaClaves {
                        Button("Conseguir una clave") { abrirURL(url) }
                    }
                    #endif
                } header: { Text("Clave") } footer: {
                    Text("Se sincroniza con tus otros dispositivos por iCloud.")
                }
                Section {
                    TextField("Modelo", text: $modelo)
                        #if !os(macOS) && !os(tvOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    Button("Ver los modelos disponibles") { cargarModelos() }
                        .disabled(clave.isEmpty || cargando)
                    if !modelos.isEmpty {
                        SelectorOpciones(titulo: String(localized: "Elegir"), seleccion: $modelo, opciones: modelos.map { ($0, $0) })
                    }
                    Button("Volver al modelo recomendado (\(proveedor.modeloPorDefecto))") { modelo = proveedor.modeloPorDefecto }
                } header: { Text("Modelo") }
                Section {
                    Toggle("Permitir enviar datos a \(proveedor.empresa)", isOn: $permitido)
                } header: { Text("Privacidad") } footer: {
                    Text(proveedor.textoPermiso)
                }
            }
            Section {
                Button {
                    probar()
                } label: {
                    HStack { Text("Probar"); if cargando { Spacer(); ProgressView() } }
                }
                .disabled(cargando || (proveedor.necesitaClave && clave.isEmpty))
                Button("Usar este proveedor como profesor") {
                    guardar()
                    UserDefaults.standard.set(proveedor.rawValue, forKey: ProveedorIA.claveActual)
                }
                if let resultado {
                    Text(resultado).foregroundStyle(correcto ? .green : .red).font(.callout)
                }
            }
            if proveedor.necesitaClave, !clave.isEmpty {
                Section {
                    Button("Borrar la clave", role: .destructive) { clave = ""; guardar() }
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle(proveedor.nombre)
        .onAppear {
            clave = proveedor.clave
            modelo = proveedor.modelo
            permitido = proveedor.permitido
        }
        .onChange(of: permitido) { _, v in proveedor.permitido = v }
        .onDisappear { guardar() }
    }

    private func guardar() {
        guard proveedor.necesitaClave else { return }
        if clave != proveedor.clave { proveedor.clave = clave }
        let m = modelo.trimmingCharacters(in: .whitespaces)
        if !m.isEmpty, m != proveedor.modelo { proveedor.modelo = m }
    }

    private func cargarModelos() {
        guardar()
        cargando = true
        Task {
            defer { cargando = false }
            do {
                modelos = try await ServicioIA.modelos(proveedor)
                if modelos.isEmpty { resultado = String(localized: "La API no ha devuelto modelos."); correcto = false }
            } catch {
                resultado = error.localizedDescription; correcto = false
            }
        }
    }

    private func probar() {
        guardar()
        cargando = true
        resultado = nil
        Task {
            defer { cargando = false }
            do {
                let r = try await ServicioIA.enviar(PeticionIA(
                    sistema: "You are a chess teacher. Answer in one sentence, in \(Profesor.nombreIdioma).",
                    mensajes: [MensajeIA(rol: .usuario, texto: String(localized: "¿Cuál es la idea principal de la apertura italiana?"))],
                    maxTokens: 200), proveedor: proveedor)
                resultado = String(localized: "Funciona: \(r)")
                correcto = true
            } catch {
                resultado = error.localizedDescription
                correcto = false
            }
        }
    }
}

/// Direcciones públicas de la app (código fuente y política de privacidad en GitHub).
enum Enlaces {
    static let usuario = "martagc17"
    static let codigo = "github.com/\(usuario)/AjedrezIA"
    static let privacidad = "\(usuario).github.io/AjedrezIA/privacidad.html"
}
