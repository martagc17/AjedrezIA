import SwiftUI
import UserNotifications

@main
struct AjedrezIAApp: App {
    @Environment(\.scenePhase) private var fase

    init() {
        // Si estaba elegido un juego de piezas que ya no existe, se vuelve al de por defecto.
        let d = UserDefaults.standard
        if let v = d.string(forKey: JuegoPiezas.clave), JuegoPiezas(rawValue: v) == nil {
            d.removeObject(forKey: JuegoPiezas.clave)
        }
    }

    var body: some Scene {
        WindowGroup {
            RaizView()
                .task {
                    #if os(macOS)
                    // `-capturaMac nombre.png`: guarda la ventana (1440×900 pt) y cierra (capturas de la tienda).
                    if let nombre = UserDefaults.standard.string(forKey: "capturaMac") { CapturaMac.programar(nombre) }
                    #endif
                    NSUbiquitousKeyValueStore.default.synchronize()
                    // `-sinGameCenter YES` al lanzar evita la pantalla de Game Center (pruebas en el simulador).
                    if !UserDefaults.standard.bool(forKey: "sinGameCenter") { GameCenter.compartido.autenticar() }
                    RedLocal.compartido.arrancar()
                    #if !os(tvOS)
                    UNUserNotificationCenter.current().delegate = AvisosICloud.compartido
                    #endif
                    await PartidasICloud.compartido.arrancar()
                    await SincroClaves.compartido.sincronizar()
                    await Motor.compartido.arrancar()
                }
        }
        .onChange(of: fase) {
            if fase == .active {
                RedLocal.compartido.alVolver()
                Task {
                    await PartidasICloud.compartido.arrancar()
                    await SincroClaves.compartido.sincronizar()
                    await GameCenter.compartido.recargar()
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800)
        #endif
    }
}

struct RaizView: View {
    // `-pestanaInicial ajustes` al lanzar abre otra pestaña (para probar en el simulador).
    @State private var pestana = UserDefaults.standard.string(forKey: "pestanaInicial") ?? "jugar"

    var body: some View {
        TabView(selection: $pestana) {
            Tab("Jugar", systemImage: "checkerboard.rectangle", value: "jugar") { JugarView() }
            Tab("Aprender", systemImage: "graduationcap", value: "aprender") { AprenderView() }
            Tab("Analizar", systemImage: "chart.xyaxis.line", value: "analizar") { AnalizarView() }
            Tab("Online", systemImage: "person.2", value: "online") { OnlineView() }
            Tab("Ajustes", systemImage: "gearshape", value: "ajustes") { AjustesView() }
        }
        #if !os(tvOS)
        .tabViewStyle(.sidebarAdaptable)
        #endif
        .onChange(of: GameCenter.compartido.partidaParaAbrir) {
            if GameCenter.compartido.partidaParaAbrir != nil { pestana = "online" }
        }
        .onChange(of: PartidasICloud.compartido.paraAbrir) {
            if PartidasICloud.compartido.paraAbrir != nil { pestana = "online" }
        }
        .onChange(of: RedLocal.compartido.pedirAbrir) {
            if RedLocal.compartido.pedirAbrir { pestana = "online" }
        }
        .alert(item: Binding(get: { RedLocal.compartido.invitacion }, set: { if $0 == nil { RedLocal.compartido.invitacion = nil } })) { inv in
            Alert(title: Text("\(inv.nombre) quiere jugar contigo"),
                  message: Text(inv.yoConBlancas ? String(localized: "Tú llevarías las blancas.") : String(localized: "Tú llevarías las negras.")),
                  primaryButton: .default(Text("Jugar")) { RedLocal.compartido.aceptar(inv) },
                  secondaryButton: .cancel(Text("Ahora no")) { RedLocal.compartido.rechazar(inv) })
        }
    }
}

struct AprenderView: View {
    private var progreso: Progreso { Progreso.compartido }
    /// `-abrirAprender problemas|aperturas|leccion:N`: entra directamente (capturas de la tienda).
    @State private var abrir: String? = UserDefaults.standard.string(forKey: "abrirAprender")

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { LeccionesView() } label: {
                        fila(String(localized: "Lecciones"), "book", String(localized: "De cómo se mueven las piezas a los finales. \(progreso.leccionesHechas.count) de \(Biblioteca.lecciones.count) terminadas."))
                    }
                    NavigationLink { ProblemasView() } label: {
                        fila(String(localized: "Problemas tácticos"), "puzzlepiece", String(localized: "\(Biblioteca.problemas.count) problemas de Lichess adaptados a tu nivel (\(Int(progreso.eloProblemas)))."))
                    }
                    NavigationLink { AperturasView() } label: {
                        fila(String(localized: "Aperturas"), "book.pages", String(localized: "Practica \(Biblioteca.aperturas.count) líneas hasta memorizarlas."))
                    }
                }
                Section {
                    Text("En cualquier ejercicio puedes pedir una pista o preguntar al profesor. El profesor es la IA que elijas en Ajustes y siempre se apoya en Stockfish para no equivocarse con las jugadas.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .navigationDestination(item: $abrir) { destino in
                if destino == "problemas" { ProblemasView() }
                else if destino == "aperturas" { AperturasView() }
                else if destino.hasPrefix("leccion:"), let n = Int(destino.dropFirst(8)), Biblioteca.lecciones.indices.contains(n) {
                    LeccionView(leccion: Biblioteca.lecciones[n])
                }
            }
            .navigationTitle("Aprender")
        }
    }

    private func fila(_ titulo: String, _ icono: String, _ texto: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icono).font(.title2).frame(width: 36).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.headline)
                Text(texto).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

#if os(macOS)
/// Captura de la propia ventana sin permiso de grabación de pantalla (para las capturas de la App Store).
@MainActor enum CapturaMac {
    static func programar(_ nombre: String) {
        let espera = UserDefaults.standard.double(forKey: "capturaEspera")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
            let pantalla = w.screen?.visibleFrame ?? .zero
            w.setFrame(NSRect(x: pantalla.minX, y: pantalla.maxY - 900, width: 1440, height: 900), display: true)
            try? await Task.sleep(for: .seconds(espera > 0 ? espera : 10))
            guard let vista = w.contentView?.superview ?? w.contentView,
                  let rep = vista.bitmapImageRepForCachingDisplay(in: vista.bounds) else { return }
            vista.cacheDisplay(in: vista.bounds, to: rep)
            let url = nombre.hasPrefix("/") ? URL(fileURLWithPath: nombre) : FileManager.default.temporaryDirectory.appendingPathComponent(nombre)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            NSApp.terminate(nil)
        }
    }
}
#endif
