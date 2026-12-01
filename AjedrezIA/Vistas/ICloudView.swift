import SwiftUI
import ChessKit

/// Sección «Mis dispositivos (iCloud)» de la pestaña Online.
struct SeccionICloud: View {
    private var svc: PartidasICloud { PartidasICloud.compartido }
    @State private var elegido: DispositivoICloud?
    var abrir: (String) -> Void

    var body: some View {
        Section {
            if !svc.disponible {
                Text("Inicia sesión en iCloud en este dispositivo para jugar con tus otros dispositivos estén donde estén.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(svc.partidas) { p in fila(p) }
                if svc.dispositivos.isEmpty {
                    HStack(spacing: 10) {
                        if svc.cargando { ProgressView() }
                        Text("Abre Ajedrez IA (build 20 o posterior) en tus otros dispositivos con esta misma cuenta de iCloud y aparecerán aquí.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                ForEach(svc.dispositivos) { d in
                    Button { elegido = d } label: {
                        HStack {
                            let p = RedLocal.partes(d.nombre)
                            Image(systemName: Self.icono(p.dispositivo)).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.jugador ?? p.dispositivo).foregroundStyle(.primary)
                                Text(p.jugador != nil ? "\(p.dispositivo) · \(visto(d.visto))" : visto(d.visto))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Invitar").foregroundStyle(Color.accentColor)
                        }
                    }
                }
                if let e = svc.error { Text(e).font(.callout).foregroundStyle(.red) }
            }
        } header: {
            Text("Mis dispositivos (iCloud)")
        } footer: {
            Text("Partidas por turnos entre tus dispositivos con la misma cuenta, desde cualquier sitio con internet. Cuando le toca, al otro le llega un aviso (en el Apple TV, al abrir la app).")
        }
        .confirmationDialog("Invitar a \(elegido?.nombre ?? "")", isPresented: Binding(get: { elegido != nil }, set: { if !$0 { elegido = nil } }),
                            titleVisibility: .visible) {
            Button("Yo con blancas") { invitar(true) }
            Button("Yo con negras") { invitar(false) }
            Button("Al azar") { invitar(Bool.random()) }
            Button("Cancelar", role: .cancel) { elegido = nil }
        }
    }

    private func invitar(_ blancas: Bool) {
        guard let d = elegido else { return }
        elegido = nil
        Task { if let id = await svc.invitar(d, conBlancas: blancas) { abrir(id) } }
    }

    private func fila(_ p: PartidaICloud) -> some View {
        let yo = svc.miID
        let destacar = p.miTurno(yo) || (p.estado == .invitada && p.creador != yo) || (p.tablasDe != nil && p.tablasDe != yo)
        return Button { abrir(p.id) } label: {
            HStack {
                Image(systemName: destacar ? "circle.fill" : "circle")
                    .foregroundStyle(destacar ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Contra \(p.rival(yo))").foregroundStyle(.primary)
                    Text(Self.estado(p, yo: yo)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "icloud").foregroundStyle(.tertiary)
            }
        }
        #if !os(tvOS)
        .swipeActions {
            if p.terminada || p.estado == .rechazada {
                Button(role: .destructive) { Task { await svc.borrar(p.id) } } label: { Label("Borrar", systemImage: "trash") }
            }
        }
        #endif
    }

    static func estado(_ p: PartidaICloud, yo: String) -> String {
        switch p.estado {
        case .invitada: return p.creador == yo ? String(localized: "Esperando a que acepte") : String(localized: "Te invita a jugar")
        case .rechazada: return String(localized: "No ha aceptado la partida")
        case .terminada:
            let r = p.partida.resultado
            if r == "1/2-1/2" { return String(localized: "Tablas") }
            let gana = (r == "1-0" && p.soyBlancas(yo)) || (r == "0-1" && !p.soyBlancas(yo))
            return gana ? String(localized: "Ganaste") : String(localized: "Perdiste")
        case .jugando:
            if p.tablasDe != nil, p.tablasDe != yo { return String(localized: "Te propone tablas") }
            return p.miTurno(yo) ? String(localized: "Te toca") : String(localized: "Turno del rival")
        }
    }

    private func visto(_ f: Date) -> String {
        if Date().timeIntervalSince(f) < 120 { return String(localized: "activo ahora") }
        return String(localized: "visto \(f.formatted(.relative(presentation: .named)))")
    }

    static func icono(_ n: String) -> String {
        let s = n.lowercased()
        if s.contains("tv") || s.contains("salón") || s.contains("salon") { return "appletv" }
        if s.contains("ipad") { return "ipad" }
        if s.contains("iphone") { return "iphone" }
        if s.contains("mac") { return "laptopcomputer" }
        return "display"
    }
}

/// Partida por iCloud entre dos dispositivos de la misma cuenta.
struct PartidaICloudView: View {
    let id: String
    private var svc: PartidasICloud { PartidasICloud.compartido }
    @State private var vista: Int?
    @State private var confirmarAbandono = false
    @State private var enviando = false
    @Environment(\.colorScheme) private var esquema
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        Group {
            if let p = svc.partidas.first(where: { $0.id == id }) {
                let yo = svc.miID
                DisposicionTablero(foco: p.terminada ? "final" : (p.tablasDe != nil && p.tablasDe != yo) ? "tablas" : nil) {
                    TableroView(
                        tablero: p.partida.tablero(tras: vista),
                        blancasAbajo: p.soyBlancas(yo),
                        ultima: ultima(p),
                        interactivo: p.miTurno(yo) && vista == nil && !enviando,
                        colorJugable: p.miColor(yo)
                    ) { uci in hacer { await svc.mover(id, uci) } }
                } panel: {
                    panel(p, yo: yo)
                }
                .confirmationDialog("¿Abandonar la partida?", isPresented: $confirmarAbandono, titleVisibility: .visible) {
                    Button("Abandonar", role: .destructive) { hacer { await svc.abandonar(id) } }
                }
            } else {
                ContentUnavailableView("No se encuentra la partida", systemImage: "icloud.slash")
            }
        }
        .navigationTitle("Por iCloud")
        .task {
            // Mientras está en pantalla se mira cada pocos segundos si el otro ha movido.
            while !Task.isCancelled {
                await svc.refrescar(id)
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private func hacer(_ accion: @escaping () async -> Void) {
        Task {
            enviando = true
            await accion()
            enviando = false
        }
    }

    private func ultima(_ p: PartidaICloud) -> String? {
        let n = vista ?? p.jugadas.count
        return n > 0 ? p.jugadas[n - 1] : nil
    }

    @ViewBuilder
    private func panel(_ p: PartidaICloud, yo: String) -> some View {
        let rival = p.rival(yo)
        VStack(alignment: .leading, spacing: 12) {
            Text("Contra \(rival)").font(.title2.bold())
            Text(p.miColor(yo).juegasCon + " · " + String(localized: "por iCloud")).foregroundStyle(.secondary)

            switch p.estado {
            case .invitada where p.creador != yo:
                BannerDuo(tono: .info, titulo: String(localized: "\(rival) te invita a jugar")) {
                    Text(p.miColor(yo).juegasCon + ".").font(.callout)
                } botones: {
                    HStack(spacing: Espacio.duo(10)) {
                        Button("Jugar") { hacer { await svc.aceptarInvitacion(id) } }
                            .buttonStyle(BotonDuo.principal(.info)).encimaAlEnfocar()
                        Button("Ahora no") { hacer { await svc.rechazarInvitacion(id) }; cerrar() }
                            .buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                    }
                }
            case .invitada:
                Tarjeta(color: .gray) {
                    Text("Esperando a que \(rival) acepte la invitación.").bold()
                    Text("Le ha llegado un aviso. Puedes cerrar la app: te avisaremos cuando acepte.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            case .rechazada:
                BannerDuo(tono: .fallo, titulo: String(localized: "\(rival) no ha aceptado")) {
                    EmptyView()
                } botones: {
                    Button("Borrar la invitación") { hacer { await svc.borrar(id) }; cerrar() }
                        .buttonStyle(BotonDuo.principal(.fallo)).encimaAlEnfocar()
                }
            case .terminada:
                final(p, yo: yo)
            case .jugando:
                Tarjeta(color: p.miTurno(yo) ? .green : .gray) {
                    if enviando {
                        HStack { ProgressView(); Text("Enviando…") }
                    } else {
                        Text(p.miTurno(yo) ? String(localized: "Te toca mover.") : String(localized: "Esperando la jugada de \(rival). Te llegará un aviso.")).bold()
                    }
                    if p.tablasDe == yo {
                        Text("Has propuesto tablas. Esperando la respuesta de \(rival)…").font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let r = p.tablasRechazadasPor, r != yo, p.miTurno(yo) {
                    Tarjeta(color: .orange) { Text("\(rival) no ha aceptado las tablas. Seguid jugando.").bold() }
                }
                if let d = p.tablasDe, d != yo {
                    BannerDuo(tono: .info, titulo: String(localized: "\(rival) propone tablas")) {
                        EmptyView()
                    } botones: {
                        HStack(spacing: Espacio.duo(10)) {
                            Button("Aceptar") { hacer { await svc.aceptarTablas(id) } }
                                .buttonStyle(BotonDuo.principal(.info)).encimaAlEnfocar()
                            Button("Seguir jugando") { hacer { await svc.rechazarTablas(id) } }
                                .buttonStyle(BotonDuo.secundario(esquema, texto: .secondary)).encimaAlEnfocar()
                        }
                    }
                    .id("tablas")
                }
            }

            if let e = svc.error { Text(e).font(.callout).foregroundStyle(.red) }

            if !p.jugadas.isEmpty || p.estado == .jugando {
                NavegacionView(total: p.jugadas.count, seleccion: $vista)
                    .seccionDeFoco()
                ListaJugadasView(sanes: p.partida.sanes, fen: p.partida.fenInicial, seleccion: $vista)
                    .frame(maxWidth: ListaJugadasView.ancho.max * 1.3, alignment: .leading)
                    .seccionDeFoco()
            }

            Spacer(minLength: 12)

            if p.estado == .jugando {
                HStack(spacing: Espacio.duo(10)) {
                    Button("Proponer tablas") { hacer { await svc.proponerTablas(id) } }
                        .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
                        .disabled(p.tablasDe != nil || enviando)
                    Button("Abandonar") { confirmarAbandono = true }
                        .buttonStyle(BotonDuo.secundario(esquema, texto: Duo.rojo)).encimaAlEnfocar()
                        .disabled(enviando)
                }
                .seccionDeFoco()
            }
        }
    }

    private func final(_ p: PartidaICloud, yo: String) -> some View {
        let r = p.partida.resultado
        let gana = (r == "1-0" && p.soyBlancas(yo)) || (r == "0-1" && !p.soyBlancas(yo))
        let tono: TonoDuo = gana ? .acierto : r == "1/2-1/2" ? .aviso : .fallo
        return BannerDuo(tono: tono, titulo: gana ? String(localized: "¡Has ganado!") : r == "1/2-1/2" ? String(localized: "Tablas") : String(localized: "Has perdido")) {
            VStack(alignment: .leading, spacing: 6) {
                if let f = p.fin { Text(f).font(.system(.headline, design: .rounded)).foregroundStyle(tono.texto(esquema)) }
                if vista == nil, let e = p.partida.tablero().explicacionFinal { Text(e.texto).font(.callout) }
            }
        } botones: {
            VStack(spacing: Espacio.duo(6)) {
                NavigationLink {
                    AnalisisPartidaView(partida: p.partida, colorAlumno: p.miColor(yo))
                } label: { Text("Analizar la partida") }
                .buttonStyle(BotonDuo.principal(tono)).encimaAlEnfocar()
                Button("Borrar de iCloud") { hacer { await svc.borrar(id) }; cerrar() }
                    .buttonStyle(BotonDuo.secundario(esquema)).encimaAlEnfocar()
            }
        }
        .id("final")
    }
}
