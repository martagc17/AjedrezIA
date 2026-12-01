import SwiftUI
import GameKit
import ChessKit

struct OnlineView: View {
    private var gc: GameCenter { GameCenter.compartido }
    @State private var abierta: GKTurnBasedMatch?
    @State private var mostrarCasa = false
    @State private var abiertaICloud: String?
    private var icloud: PartidasICloud { PartidasICloud.compartido }
    private var red: RedLocal { RedLocal.compartido }

    var body: some View {
        NavigationStack {
            List {
                SeccionCasa { mostrarCasa = true }
                SeccionICloud { abiertaICloud = $0 }
                if !gc.autenticado {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Inicia sesión en Game Center", systemImage: "person.crop.circle.badge.exclamationmark").font(.headline)
                            Text("Las partidas online son por turnos: haces tu jugada cuando puedas y a tu rival le llega un aviso. Puedes tener varias partidas a la vez.")
                                .foregroundStyle(.secondary)
                            if let e = gc.error { Text(e).font(.callout).foregroundStyle(.red) }
                            Button("Conectar con Game Center") { gc.autenticar() }.buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    Section {
                        Button { gc.nuevaPartida() } label: { Label("Nueva partida (invitar o buscar rival)", systemImage: "plus.circle.fill") }
                    } header: {
                        Text("Game Center")
                    } footer: {
                        Text("Conectado como \(gc.nombreJugador). Durante las partidas online el profesor y el motor están desactivados.")
                    }
                    let mias = gc.partidas.filter { $0.status != .ended }
                    let acabadas = gc.partidas.filter { $0.status == .ended }
                    Section("En juego") {
                        if mias.isEmpty { Text("No tienes partidas en marcha.").foregroundStyle(.secondary) }
                        ForEach(mias, id: \.matchID) { m in fila(m) }
                    }
                    if !acabadas.isEmpty {
                        Section("Terminadas") {
                            ForEach(acabadas, id: \.matchID) { m in fila(m) }
                        }
                    }
                    if let e = gc.error { Section { Text(e).foregroundStyle(.red).font(.callout) } }
                }
            }
            .navigationTitle("Online")
            .refreshable { await gc.recargar(); await icloud.recargar() }
            .task {
                // Con la pestaña a la vista, las partidas por iCloud se miran cada 15 s
                // (en el Apple TV no llegan notificaciones).
                while !Task.isCancelled {
                    await icloud.recargar()
                    try? await Task.sleep(for: .seconds(15))
                }
            }
            .onChange(of: icloud.paraAbrir, initial: true) {
                if let id = icloud.paraAbrir { abiertaICloud = id; icloud.paraAbrir = nil }
            }
            .navigationDestination(item: $abierta) { m in PartidaOnlineView(match: m) }
            .navigationDestination(isPresented: $mostrarCasa) { PartidaCasaView() }
            .navigationDestination(item: $abiertaICloud) { id in PartidaICloudView(id: id) }
            .onAppear { abrirCasaSiHaceFalta() }
            .onChange(of: red.pedirAbrir) { abrirCasaSiHaceFalta() }
            .onChange(of: gc.partidaParaAbrir) {
                if let m = gc.partidaParaAbrir { abierta = m; gc.partidaParaAbrir = nil }
            }
        }
    }

    private func abrirCasaSiHaceFalta() {
        if red.pedirAbrir { red.pedirAbrir = false; mostrarCasa = true }
    }

    private func fila(_ m: GKTurnBasedMatch) -> some View {
        Button { abierta = m } label: {
            HStack {
                Image(systemName: gc.esMiTurno(m) ? "circle.fill" : "circle")
                    .foregroundStyle(gc.esMiTurno(m) ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Contra \(gc.nombreRival(m))").foregroundStyle(.primary)
                    Text(estado(m)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
            }
        }
        #if !os(tvOS)
        .swipeActions {
            if m.status == .ended {
                Button(role: .destructive) { Task { await gc.borrar(m) } } label: { Label("Borrar", systemImage: "trash") }
            }
        }
        #endif
    }

    private func estado(_ m: GKTurnBasedMatch) -> String {
        if m.status == .ended {
            let yo = m.participants.first { $0.player?.gamePlayerID == gc.miID }
            switch yo?.matchOutcome {
            case .won: return String(localized: "Ganaste")
            case .lost, .quit, .timeExpired: return String(localized: "Perdiste")
            case .tied: return String(localized: "Tablas")
            default: return String(localized: "Terminada")
            }
        }
        if gc.esMiTurno(m) { return String(localized: "Te toca") }
        if m.status == .matching { return String(localized: "Buscando rival…") }
        return String(localized: "Turno del rival")
    }
}

@MainActor
@Observable
final class ModeloOnline {
    var match: GKTurnBasedMatch
    var datos: DatosOnline?
    var vista: Int?
    var enviando = false
    var error: String?
    var proponerTablas = false
    /// He pulsado «Seguir jugando» ante unas tablas del rival.
    private var rechaceTablas = false

    init(match: GKTurnBasedMatch) { self.match = match }

    private var gc: GameCenter { GameCenter.compartido }

    var partida: Partida { datos?.partida ?? Partida() }
    var miColor: Piece.Color {
        guard let d = datos else { return .white }      // quien crea la partida juega con blancas
        return d.idBlancas == gc.miID ? .white : .black
    }
    var miTurno: Bool { gc.esMiTurno(match) }
    var terminada: Bool { match.status == .ended || partida.resultado != nil }
    var rivalPropusoTablas: Bool {
        guard let p = datos?.tablasPropuestasPor else { return false }
        return p != gc.miID && miTurno
    }

    func cargar() async {
        match = await gc.refrescar(match)
        do {
            datos = try await gc.cargarDatos(match)
            if datos == nil, miTurno {
                // Partida nueva: la empiezo yo con blancas.
                let yo = gc.nombreJugador
                datos = DatosOnline(partida: Partida(blancas: yo, negras: gc.nombreRival(match)), idBlancas: gc.miID)
            }
            await gc.cerrarSiRivalSeFue(datos, en: match)
        } catch {
            self.error = error.localizedDescription
        }
        if match.status == .ended, let d = datos, !d.partida.jugadas.isEmpty {
            guardarEnArchivo(d)
        }
    }

    func mover(_ uci: String) {
        guard miTurno, !terminada, var d = datos, vista == nil, !enviando else { return }
        var t = d.partida.tablero()
        guard t.turno == miColor, t.jugar(uci) != nil else { return }
        d.partida.jugadas.append(uci)
        if d.partida.negras == "Negras" || d.partida.negras == String(localized: "Negras") || d.partida.negras == String(localized: "Buscando rival…") || d.partida.negras == "Buscando rival…" { d.partida.negras = gc.nombreRival(match) }
        let rivalLasPropuso = d.tablasPropuestasPor.map { $0 != gc.miID } ?? false
        d.tablasRechazadas = (rechaceTablas || rivalLasPropuso) ? true : nil
        rechaceTablas = false
        d.tablasPropuestasPor = proponerTablas ? gc.miID : nil
        proponerTablas = false
        enviar(d)
    }

    func aceptarTablas() {
        guard var d = datos else { return }
        d.partida.resultadoForzado = "1/2-1/2"
        d.fin = "tablas"
        enviar(d)
    }

    func rechazarTablas() {
        datos?.tablasPropuestasPor = nil
        rechaceTablas = true
    }

    /// El rival no aceptó las tablas que le propuse en mi jugada anterior.
    var rivalRechazoTablas: Bool { datos?.tablasRechazadas == true && miTurno && !terminada }

    func abandonar() {
        Task {
            enviando = true
            defer { enviando = false }
            do {
                try await gc.abandonar(datos, en: match)
                await cargar()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func enviar(_ d: DatosOnline) {
        let anterior = datos
        datos = d
        Task {
            enviando = true
            defer { enviando = false }
            do {
                try await gc.enviar(d, en: match)
                await cargar()
            } catch {
                datos = anterior
                self.error = String(localized: "No se pudo enviar la jugada: \(error.localizedDescription)")
            }
        }
    }

    private func guardarEnArchivo(_ d: DatosOnline) {
        let clave = "online.guardada.\(match.matchID)"
        guard !UserDefaults.standard.bool(forKey: clave) else { return }
        UserDefaults.standard.set(true, forKey: clave)
        Archivo.compartido.guardar(d.partida, titulo: String(localized: "Online contra \(gc.nombreRival(match))"), colorAlumno: miColor.codigo)
    }
}

struct PartidaOnlineView: View {
    @State private var modelo: ModeloOnline
    @State private var confirmarAbandono = false
    @Environment(\.colorScheme) private var esquema
    private var gc: GameCenter { GameCenter.compartido }

    init(match: GKTurnBasedMatch) { _modelo = State(initialValue: ModeloOnline(match: match)) }

    var body: some View {
        DisposicionTablero {
            TableroView(
                tablero: modelo.partida.tablero(tras: modelo.vista),
                blancasAbajo: modelo.miColor == .white,
                ultima: ultima,
                interactivo: modelo.miTurno && !modelo.terminada && modelo.vista == nil && !modelo.enviando,
                colorJugable: modelo.miColor
            ) { modelo.mover($0) }
        } panel: {
            VStack(alignment: .leading, spacing: 12) {
                Text("Contra \(gc.nombreRival(modelo.match))").font(.title2.bold())
                Text(modelo.miColor.juegasCon).foregroundStyle(.secondary)
                if modelo.terminada {
                    let r = modelo.partida.resultado
                    let gana = (r == "1-0" && modelo.miColor == .white) || (r == "0-1" && modelo.miColor == .black)
                    let tono: TonoDuo = gana ? .acierto : r == "1/2-1/2" ? .aviso : .fallo
                    BannerDuo(tono: tono, titulo: gana ? String(localized: "¡Has ganado!") : r == "1/2-1/2" ? String(localized: "Tablas") : String(localized: "Has perdido")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(resultadoTexto).font(.system(.headline, design: .rounded)).foregroundStyle(tono.texto(esquema))
                            if modelo.vista == nil, let e = modelo.partida.tablero().explicacionFinal {
                                Text(e.texto).font(.callout)
                            }
                        }
                    } botones: { EmptyView() }
                } else {
                    Tarjeta(color: modelo.miTurno ? .green : .gray) {
                        if modelo.enviando {
                            HStack { ProgressView(); Text("Enviando…") }
                        } else {
                            Text(modelo.miTurno ? String(localized: "Te toca mover.") : String(localized: "Esperando la jugada de tu rival. Te avisaremos.")).bold()
                        }
                    }
                }
                if modelo.rivalRechazoTablas {
                    Tarjeta(color: .orange) {
                        Text("Tu rival no ha aceptado las tablas. Seguid jugando.").bold()
                    }
                }
                if modelo.rivalPropusoTablas, !modelo.terminada {
                    Tarjeta(color: .blue) {
                        Text("Tu rival propone tablas.").bold()
                        HStack {
                            Button("Aceptar") { modelo.aceptarTablas() }.buttonStyle(.borderedProminent)
                            Button("Seguir jugando") { modelo.rechazarTablas() }.buttonStyle(.bordered)
                        }
                    }
                }
                if let e = modelo.error { Text(e).foregroundStyle(.red).font(.callout) }
                HStack {
                    NavegacionView(total: modelo.partida.jugadas.count, seleccion: $modelo.vista)
                    Spacer()
                    if !modelo.terminada {
                        Toggle("Proponer tablas", isOn: $modelo.proponerTablas)
                            .disabled(!modelo.miTurno)
                            .fixedSize()
                        Button(role: .destructive) { confirmarAbandono = true } label: { Image(systemName: "flag") }
                            .buttonStyle(.bordered)
                    }
                }
                .seccionDeFoco()
                ListaJugadasView(sanes: modelo.partida.sanes, fen: modelo.partida.fenInicial, seleccion: $modelo.vista)
                if modelo.terminada, !modelo.partida.jugadas.isEmpty {
                    NavigationLink {
                        AnalisisPartidaView(partida: modelo.partida, colorAlumno: modelo.miColor)
                    } label: { Label("Analizar con Stockfish y el profesor", systemImage: "chart.xyaxis.line") }
                    .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("Partida online")
        .task { await modelo.cargar() }
        .onChange(of: gc.revision) { Task { await modelo.cargar() } }
        .confirmationDialog("¿Abandonar la partida?", isPresented: $confirmarAbandono, titleVisibility: .visible) {
            Button("Abandonar", role: .destructive) { modelo.abandonar() }
        }
    }

    private var ultima: String? {
        let n = modelo.vista ?? modelo.partida.jugadas.count
        return n > 0 ? modelo.partida.jugadas[n - 1] : nil
    }

    private var resultadoTexto: String {
        let r = modelo.partida.resultado
        if modelo.datos?.fin == "abandono" {
            let ganaBlancas = r == "1-0"
            return (ganaBlancas == (modelo.miColor == .white)) ? String(localized: "Tu rival ha abandonado. ¡Has ganado!") : String(localized: "Has abandonado.")
        }
        if let f = modelo.partida.tablero().descripcionFinal { return f }
        switch r {
        case "1/2-1/2": return String(localized: "Tablas.")
        case "1-0": return modelo.miColor == .white ? String(localized: "¡Has ganado!") : String(localized: "Has perdido.")
        case "0-1": return modelo.miColor == .black ? String(localized: "¡Has ganado!") : String(localized: "Has perdido.")
        default: return String(localized: "Partida terminada.")
        }
    }
}
