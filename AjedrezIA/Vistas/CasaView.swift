import SwiftUI
import ChessKit
#if canImport(UIKit)
import UIKit
#endif

/// Sección «En casa» de la pestaña Online: dispositivos de la misma red con Ajedrez IA abierta.
struct SeccionCasa: View {
    private var red: RedLocal { RedLocal.compartido }
    @AppStorage(RedLocal.claveNombre) private var nombre = ""
    @AppStorage(RedLocal.claveJugador) private var jugador = ""
    @State private var elegido: DispositivoLocal?
    var abrirPartida: () -> Void

    var body: some View {
        Section {
            if let j = red.juego {
                Button(action: abrirPartida) {
                    Label(j.fin == nil ? String(localized: "Volver a la partida con \(j.rival)") : String(localized: "Ver la partida con \(j.rival)"),
                          systemImage: "checkerboard.rectangle")
                }
            }
            if let e = red.estado {
                HStack {
                    ProgressView()
                    Text(e).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancelar") { red.cancelarInvitacion() }
                }
            }
            TextField("Tu nombre", text: $jugador, prompt: Text("Tu nombre (quién juega aquí)"))
                .onSubmit { red.renombrar() }
            if red.dispositivos.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Buscando dispositivos… Abre Ajedrez IA en el otro dispositivo, conectado a la misma red.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(red.dispositivos) { d in
                Button { elegido = d } label: {
                    HStack {
                        let p = RedLocal.partes(d.nombre)
                        Image(systemName: icono(p.dispositivo)).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.jugador ?? p.dispositivo).foregroundStyle(.primary)
                            if p.jugador != nil {
                                Text(p.dispositivo).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text("Jugar").foregroundStyle(Color.accentColor)
                    }
                }
                .disabled(red.estado != nil)
            }
            if let e = red.error { Text(e).font(.callout).foregroundStyle(.red) }
            TextField("Nombre de este dispositivo", text: $nombre, prompt: Text("Dispositivo: \(RedLocal.nombrePorDefecto)"))
                .onSubmit { red.renombrar() }
        } header: {
            Text("En casa (misma red)")
        } footer: {
            Text("Juega contra otro iPhone, iPad, Mac o Apple TV de casa aunque tengan tu misma cuenta. Pon tu nombre para que sepan quién juega. Este dispositivo aparece como «\(red.miServicio ?? red.miNombre)».")
        }
        .task(id: jugador + "|" + nombre) {
            // Al dejar de escribir, se vuelve a anunciar con el nombre nuevo.
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { red.renombrar() }
        }
        .confirmationDialog("Jugar contra \(elegido?.nombre ?? "")", isPresented: Binding(get: { elegido != nil }, set: { if !$0 { elegido = nil } }),
                            titleVisibility: .visible) {
            Button("Yo con blancas") { invitar(true) }
            Button("Yo con negras") { invitar(false) }
            Button("Al azar") { invitar(Bool.random()) }
            Button("Cancelar", role: .cancel) { elegido = nil }
        }
    }

    private func invitar(_ blancas: Bool) {
        if let d = elegido { red.invitar(d, conBlancas: blancas) }
        elegido = nil
    }

    private func icono(_ n: String) -> String {
        let s = n.lowercased()
        if s.contains("tv") || s.contains("salón") || s.contains("salon") { return "appletv" }
        if s.contains("ipad") { return "ipad" }
        if s.contains("iphone") { return "iphone" }
        if s.contains("mac") { return "laptopcomputer" }
        return "display"
    }
}

/// Partida entre dos dispositivos de casa.
struct PartidaCasaView: View {
    private var red: RedLocal { RedLocal.compartido }
    @State private var vista: Int?
    @State private var confirmarAbandono = false
    @Environment(\.colorScheme) private var esquema
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        if let j = red.juego {
            DisposicionTablero(foco: j.fin != nil ? "final" : j.rivalProponeTablas ? "tablas" : nil) {
                TableroView(
                    tablero: j.partida.tablero(tras: vista),
                    blancasAbajo: j.miColor == .white,
                    ultima: ultima(j),
                    interactivo: j.miTurno && j.conectada && vista == nil,
                    colorJugable: j.miColor
                ) { red.mover($0) }
            } panel: {
                panel(j)
            }
            .navigationTitle("En casa")
            .onChange(of: j.fin == nil, initial: true) { _, enJuego in pantallaEncendida(enJuego) }
            .onDisappear { pantallaEncendida(false) }
            .confirmationDialog("¿Abandonar la partida?", isPresented: $confirmarAbandono, titleVisibility: .visible) {
                Button("Abandonar", role: .destructive) { red.abandonar() }
            }
        } else {
            ContentUnavailableView("No hay partida", systemImage: "checkerboard.rectangle")
        }
    }

    /// Mientras dura la partida la pantalla no se apaga sola (al apagarse, el iPhone corta la conexión).
    private func pantallaEncendida(_ si: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = si
        #endif
    }

    private func ultima(_ j: JuegoLocal) -> String? {
        let n = vista ?? j.partida.jugadas.count
        return n > 0 ? j.partida.jugadas[n - 1] : nil
    }

    @ViewBuilder
    private func panel(_ j: JuegoLocal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Contra \(j.rival)").font(.title2.bold())
            Text(j.miColor.juegasCon).foregroundStyle(.secondary)

            if let f = j.fin {
                let r = j.partida.resultado
                let gana = (r == "1-0" && j.miColor == .white) || (r == "0-1" && j.miColor == .black)
                let tono: TonoDuo = gana ? .acierto : r == "1/2-1/2" ? .aviso : .fallo
                BannerDuo(tono: tono, titulo: gana ? String(localized: "¡Has ganado!") : r == "1/2-1/2" ? String(localized: "Tablas") : String(localized: "Has perdido")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(f).font(.system(.headline, design: .rounded)).foregroundStyle(tono.texto(esquema))
                        if vista == nil, let e = j.partida.tablero().explicacionFinal { Text(e.texto).font(.callout) }
                    }
                } botones: {
                    VStack(spacing: Espacio.duo(6)) {
                        NavigationLink {
                            AnalisisPartidaView(partida: j.partida, colorAlumno: j.miColor)
                        } label: { Text("Analizar la partida") }
                        .buttonStyle(BotonDuo.principal(tono)).encimaAlEnfocar()
                        Button("Salir") { red.salir(); cerrar() }
                            .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                    }
                }
                .id("final")
            } else if j.rivalSeFue {
                BannerDuo(tono: .fallo, titulo: String(localized: "\(j.rival) ha salido")) {
                    Text("\(j.rival) ya no tiene esta partida, así que no se puede seguir. Podéis empezar otra desde la pestaña Online.")
                        .font(.callout)
                } botones: {
                    Button("Salir") { red.salir(); cerrar() }.buttonStyle(BotonDuo.principal(.fallo)).encimaAlEnfocar()
                }
            } else if !j.conectada {
                BannerDuo(tono: .aviso, titulo: String(localized: "Reconectando…")) {
                    HStack(alignment: .top, spacing: 10) {
                        ProgressView()
                        Text("Se ha perdido la conexión con \(j.rival) (por ejemplo, porque se apagó la pantalla). La partida sigue guardada y se reanudará sola en cuanto Ajedrez IA esté abierta en los dos dispositivos.")
                            .font(.callout)
                    }
                } botones: {
                    Button("Dejar la partida") { red.salir(); cerrar() }.buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                }
            } else {
                Tarjeta(color: j.miTurno ? .green : .gray) {
                    Text(j.miTurno ? String(localized: "Te toca mover.") : String(localized: "Esperando la jugada de \(j.rival)…")).bold()
                    if j.yoProponeTablas { Text("Has propuesto tablas. Esperando la respuesta de \(j.rival)…").font(.callout).foregroundStyle(.secondary) }
                }
            }

            if let a = j.aviso, j.fin == nil {
                Tarjeta(color: .orange) { Text(a).bold() }
            }

            if j.rivalProponeTablas, j.fin == nil {
                BannerDuo(tono: .info, titulo: String(localized: "\(j.rival) propone tablas")) {
                    EmptyView()
                } botones: {
                    HStack(spacing: Espacio.duo(10)) {
                        Button("Aceptar") { red.aceptarTablas() }.buttonStyle(BotonDuo.principal(.info)).encimaAlEnfocar()
                        Button("Seguir jugando") { red.rechazarTablas() }.buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                    }
                }
                .id("tablas")
            }

            NavegacionView(total: j.partida.jugadas.count, seleccion: $vista)
            ListaJugadasView(sanes: j.partida.sanes, fen: j.partida.fenInicial, seleccion: $vista)
                .frame(maxWidth: ListaJugadasView.ancho.max * 1.3, alignment: .leading)
                .seccionDeFoco()

            Spacer(minLength: 12)

            if j.fin == nil, j.conectada {
                HStack(spacing: Espacio.duo(10)) {
                    Button("Proponer tablas") { red.proponerTablas() }
                        .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                        .disabled(j.yoProponeTablas)
                    Button("Abandonar") { confirmarAbandono = true }
                        .buttonStyle(BotonDuo.secundario(esquema, texto: Duo.rojo)).encimaAlEnfocar()
                }
            }
        }
    }
}
