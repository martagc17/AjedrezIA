import Foundation
import Network
import ChessKit
#if canImport(UIKit)
import UIKit
#endif

/// Partidas entre dispositivos de casa por la red local (Bonjour + TCP), sin Game Center.
/// Sirve aunque todos los dispositivos usen la misma cuenta de Apple.
struct DispositivoLocal: Identifiable, Hashable {
    let nombre: String
    let endpoint: NWEndpoint
    var id: String { nombre }
}

enum MensajeLocal: Codable {
    case invitacion(nombre: String, invitadorConBlancas: Bool, id: String?)
    case aceptada(nombre: String)
    case rechazada
    case jugada(uci: String, total: Int)
    case abandono
    case proponerTablas
    case aceptarTablas
    case rechazarTablas
    case adios
    /// Cada pocos segundos, para notar enseguida si el otro se ha dormido.
    case latido
    /// Tras perder la conexión: «sigo teniendo la partida `id` con estas jugadas».
    case reanudar(id: String, nombre: String, jugadas: [String])
    case reanudada(jugadas: [String])
    /// El otro ya no tiene esa partida (salió de ella).
    case sinPartida
}

struct InvitacionLocal: Identifiable {
    let id = UUID()
    let nombre: String
    let yoConBlancas: Bool
    let idPartida: String
    let conexion: NWConnection
}

struct JuegoLocal {
    var id: String
    var partida: Partida
    var miColor: Piece.Color
    var rival: String
    var fin: String?
    var rivalProponeTablas = false
    var yoProponeTablas = false
    var conectada = true
    /// El rival salió de la partida: ya no se puede reanudar.
    var rivalSeFue = false
    /// Mensaje corto para quien juega aquí («ha rechazado las tablas»…).
    var aviso: String?
    var miTurno: Bool { fin == nil && partida.tablero().turno == miColor }
}

/// Lo que se guarda en el dispositivo para poder seguir la partida si la app se cierra.
private struct PartidaLocalGuardada: Codable {
    var id: String
    var partida: Partida
    var conBlancas: Bool
    var rival: String
}

@MainActor
@Observable
final class RedLocal {
    static let compartido = RedLocal()
    static let tipo = "_ajedrezia._tcp"
    static let claveNombre = "local.nombre"
    static let claveGuardada = "local.partidaEnCurso"

    var dispositivos: [DispositivoLocal] = []
    var invitacion: InvitacionLocal?
    var juego: JuegoLocal?
    var estado: String?
    var error: String?
    /// La pestaña Online lo mira para abrir la partida en cuanto empieza.
    var pedirAbrir = false
    private(set) var miServicio: String?

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var nombreAnunciado: String?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var conexion: NWConnection?
    @ObservationIgnored private var pendiente: (conexion: NWConnection, conBlancas: Bool, rival: String, id: String)?
    /// Intento de volver a conectar con el rival tras perder la conexión.
    @ObservationIgnored private var reconexion: NWConnection?
    @ObservationIgnored private var ultimoRecibido = Date()
    @ObservationIgnored private var vigilancia: Task<Void, Never>?

    static let claveJugador = "local.jugador"

    init() { restaurar() }

    static var nombrePorDefecto: String {
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return UIDevice.current.name
        #endif
    }

    /// Nombre del dispositivo (editable; por defecto el del sistema).
    var miDispositivo: String {
        let n = UserDefaults.standard.string(forKey: Self.claveNombre)?.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? Self.nombrePorDefecto : n
    }

    /// Nombre de quien juega en este dispositivo (vacío si no lo ha puesto).
    var miJugador: String {
        UserDefaults.standard.string(forKey: Self.claveJugador)?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Cómo aparece este dispositivo para los demás: «Marta · iPad», o solo el dispositivo.
    var miNombre: String {
        let j = miJugador
        let n = j.isEmpty ? miDispositivo : "\(j)\(Self.separador)\(miDispositivo)"
        return String(n.prefix(60))   // Bonjour admite hasta 63 bytes
    }

    static let separador = " · "

    /// Separa «Marta · iPad» en jugador y dispositivo.
    static func partes(_ nombre: String) -> (jugador: String?, dispositivo: String) {
        guard let r = nombre.range(of: separador) else { return (nil, nombre) }
        return (String(nombre[..<r.lowerBound]), String(nombre[r.upperBound...]))
    }

    private static var parametros: NWParameters {
        let p = NWParameters.tcp
        p.includePeerToPeer = true
        return p
    }

    // MARK: Anunciarse y buscar

    func arrancar() {
        if listener == nil { anunciar() }
        if browser == nil { buscar() }
    }

    /// Al volver la app a primer plano (por ejemplo, al encender la pantalla del iPhone):
    /// si había una partida a medias, se rehace la red y se intenta seguir.
    func alVolver() {
        guard let j = juego, j.fin == nil, !j.rivalSeFue else { arrancar(); return }
        if let l = listener, case .ready = l.state {} else {
            listener?.cancel(); listener = nil
        }
        browser?.cancel(); browser = nil
        arrancar()
        if j.conectada, Date().timeIntervalSince(ultimoRecibido) > 6 { conexionPerdida() }
        vigilar()
    }

    /// Vuelve a anunciarse con el jugador y el dispositivo guardados.
    func renombrar() {
        if listener != nil, nombreAnunciado == miNombre { return }
        listener?.cancel(); listener = nil
        anunciar()
    }

    private func anunciar() {
        do {
            let l = try NWListener(using: Self.parametros)
            nombreAnunciado = miNombre
            l.service = NWListener.Service(name: miNombre, type: Self.tipo)
            l.serviceRegistrationUpdateHandler = { [weak self] cambio in
                if case .add(let ep) = cambio, case .service(let nombre, _, _, _) = ep {
                    Task { @MainActor in self?.miServicio = nombre; self?.filtrarme() }
                }
            }
            l.newConnectionHandler = { [weak self] c in
                Task { @MainActor in self?.conexionEntrante(c) }
            }
            l.stateUpdateHandler = { [weak self, weak l] s in
                if case .failed = s {
                    Task { @MainActor in if let self, self.listener === l { self.listener = nil } }
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            self.error = String(localized: "No se pudo anunciar este dispositivo en la red: \(error.localizedDescription)")
        }
    }

    private func buscar() {
        let b = NWBrowser(for: .bonjour(type: Self.tipo, domain: nil), using: Self.parametros)
        b.browseResultsChangedHandler = { [weak self, weak b] resultados, _ in
            let lista: [DispositivoLocal] = resultados.compactMap { r in
                guard case .service(let nombre, _, _, _) = r.endpoint else { return nil }
                return DispositivoLocal(nombre: nombre, endpoint: r.endpoint)
            }
            Task { @MainActor in
                guard let self, self.browser === b else { return }
                self.dispositivos = lista.sorted { $0.nombre < $1.nombre }
                self.filtrarme()
            }
        }
        b.stateUpdateHandler = { [weak self, weak b] s in
            if case .failed = s {
                Task { @MainActor in if let self, self.browser === b { self.browser = nil } }
            }
        }
        b.start(queue: .main)
        browser = b
    }

    private func filtrarme() {
        guard let yo = miServicio else { return }
        dispositivos.removeAll { $0.nombre == yo }
    }

    // MARK: Invitar y aceptar

    func invitar(_ d: DispositivoLocal, conBlancas: Bool) {
        guard juego?.fin != nil || juego == nil else { error = String(localized: "Ya tienes una partida en casa en marcha."); return }
        cerrarConexion()
        error = nil
        estado = String(localized: "Esperando a que \(d.nombre) acepte…")
        let id = UUID().uuidString
        let c = NWConnection(to: d.endpoint, using: Self.parametros)
        pendiente = (c, conBlancas, d.nombre, id)
        c.stateUpdateHandler = { [weak self, weak c] s in
            Task { @MainActor in
                guard let self, let c else { return }
                switch s {
                case .ready:
                    self.enviar(.invitacion(nombre: self.miNombre, invitadorConBlancas: conBlancas, id: id), por: c)
                    self.recibir(c)
                case .failed, .cancelled:
                    if self.pendiente?.conexion === c {
                        self.pendiente = nil
                        self.estado = nil
                        self.error = String(localized: "No se pudo conectar con \(d.nombre). Comprueba que tiene Ajedrez IA abierta.")
                    } else if self.conexion === c {
                        self.conexionPerdida()
                    }
                default: break
                }
            }
        }
        c.start(queue: .main)
    }

    func cancelarInvitacion() {
        pendiente?.conexion.cancel()
        pendiente = nil
        estado = nil
    }

    private func conexionEntrante(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self, weak c] s in
            Task { @MainActor in
                guard let self, let c else { return }
                switch s {
                case .ready: self.recibir(c)
                case .failed, .cancelled:
                    if self.conexion === c { self.conexionPerdida() }
                    if self.invitacion?.conexion === c { self.invitacion = nil }
                default: break
                }
            }
        }
        c.start(queue: .main)
    }

    func aceptar(_ inv: InvitacionLocal) {
        invitacion = nil
        cerrarConexion()
        conexion = inv.conexion
        enviar(.aceptada(nombre: miNombre))
        empezar(rival: inv.nombre, yoConBlancas: inv.yoConBlancas, id: inv.idPartida)
    }

    func rechazar(_ inv: InvitacionLocal) {
        invitacion = nil
        enviar(.rechazada, por: inv.conexion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { inv.conexion.cancel() }
    }

    private func empezar(rival: String, yoConBlancas: Bool, id: String) {
        let p = Partida(blancas: yoConBlancas ? miNombre : rival, negras: yoConBlancas ? rival : miNombre)
        juego = JuegoLocal(id: id, partida: p, miColor: yoConBlancas ? .white : .black, rival: rival)
        estado = nil
        error = nil
        pedirAbrir = true
        ultimoRecibido = Date()
        guardar()
        vigilar()
    }

    // MARK: Jugar

    func mover(_ uci: String) {
        guard var j = juego, j.miTurno, j.conectada else { return }
        var t = j.partida.tablero()
        guard t.jugar(uci) != nil else { return }
        j.partida.jugadas.append(uci)
        j.yoProponeTablas = false
        j.rivalProponeTablas = false
        j.aviso = nil
        juego = j
        enviar(.jugada(uci: uci, total: j.partida.jugadas.count))
        guardar()
        comprobarFinal()
    }

    func proponerTablas() {
        guard juego?.fin == nil else { return }
        juego?.yoProponeTablas = true
        juego?.aviso = nil
        enviar(.proponerTablas)
    }

    func aceptarTablas() {
        guard juego?.rivalProponeTablas == true else { return }
        enviar(.aceptarTablas)
        terminar(resultado: "1/2-1/2", texto: String(localized: "Tablas de mutuo acuerdo."))
    }

    func rechazarTablas() {
        guard juego?.rivalProponeTablas == true else { return }
        juego?.rivalProponeTablas = false
        enviar(.rechazarTablas)
    }

    func abandonar() {
        guard let j = juego, j.fin == nil else { return }
        enviar(.abandono)
        terminar(resultado: j.miColor == .white ? "0-1" : "1-0", texto: String(localized: "Has abandonado."))
    }

    /// Sale de la partida y cierra la conexión.
    func salir() {
        if juego != nil { enviar(.adios) }
        let c = conexion
        conexion = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { c?.cancel() }
        reconexion?.cancel(); reconexion = nil
        vigilancia?.cancel(); vigilancia = nil
        juego = nil
        guardar()
    }

    private func comprobarFinal() {
        guard let j = juego, j.fin == nil, let texto = j.partida.tablero().descripcionFinal else { return }
        terminar(resultado: nil, texto: texto)
    }

    private func terminar(resultado: String?, texto: String) {
        guard var j = juego, j.fin == nil else { return }
        if let resultado { j.partida.resultadoForzado = resultado }
        j.fin = texto
        j.rivalProponeTablas = false
        j.yoProponeTablas = false
        j.aviso = nil
        juego = j
        guardar()
        Archivo.compartido.guardar(j.partida, titulo: String(localized: "En casa contra \(j.rival)"), colorAlumno: j.miColor.codigo)
    }

    // MARK: Seguir tras perder la conexión

    /// Guarda la partida en curso (o la borra si ya no hay ninguna a medias).
    private func guardar() {
        let d = UserDefaults.standard
        guard let j = juego, j.fin == nil, !j.rivalSeFue else { d.removeObject(forKey: Self.claveGuardada); return }
        let g = PartidaLocalGuardada(id: j.id, partida: j.partida, conBlancas: j.miColor == .white, rival: j.rival)
        if let datos = try? JSONEncoder().encode(g) { d.set(datos, forKey: Self.claveGuardada) }
    }

    /// Si la app se cerró con una partida a medias, la recupera (sin conexión, que se rehace sola).
    private func restaurar() {
        guard let datos = UserDefaults.standard.data(forKey: Self.claveGuardada),
              let g = try? JSONDecoder().decode(PartidaLocalGuardada.self, from: datos) else { return }
        var j = JuegoLocal(id: g.id, partida: g.partida, miColor: g.conBlancas ? .white : .black, rival: g.rival)
        j.conectada = false
        juego = j
        vigilar()
    }

    /// Cada 3 s: con conexión, manda un latido y comprueba que llegan los del otro;
    /// sin conexión, intenta volver a conectar con el rival.
    private func vigilar() {
        vigilancia?.cancel()
        vigilancia = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, let j = self.juego, j.fin == nil, !j.rivalSeFue else { return }
                if j.conectada {
                    self.enviar(.latido)
                    if Date().timeIntervalSince(self.ultimoRecibido) > 12 { self.conexionPerdida() }
                } else {
                    self.intentarReanudar()
                }
            }
        }
    }

    private func intentarReanudar() {
        guard reconexion == nil, let j = juego, j.fin == nil, !j.conectada, !j.rivalSeFue else { return }
        guard let d = dispositivos.first(where: { $0.nombre == j.rival })
                ?? dispositivos.first(where: { $0.nombre.hasPrefix(j.rival) }) else { return }
        let c = NWConnection(to: d.endpoint, using: Self.parametros)
        reconexion = c
        c.stateUpdateHandler = { [weak self, weak c] s in
            Task { @MainActor in
                guard let self, let c else { return }
                switch s {
                case .ready:
                    self.enviar(.reanudar(id: j.id, nombre: self.miNombre, jugadas: self.juego?.partida.jugadas ?? []), por: c)
                    self.recibir(c)
                case .failed, .cancelled:
                    if self.reconexion === c { self.reconexion = nil }
                    if self.conexion === c { self.conexionPerdida() }
                default: break
                }
            }
        }
        c.start(queue: .main)
        // Si en 8 s no contesta, se deja este intento y se probará otra vez.
        Task { [weak self, weak c] in
            try? await Task.sleep(for: .seconds(8))
            if let self, let c, self.reconexion === c { c.cancel(); self.reconexion = nil }
        }
    }

    /// Se queda con la lista de jugadas más larga si la otra es su principio
    /// (una jugada pudo enviarse justo cuando se cortó la conexión).
    private static func conciliar(_ mias: [String], _ suyas: [String]) -> [String] {
        guard suyas.count > mias.count, suyas.starts(with: mias) else { return mias }
        var p = Partida()
        p.jugadas = mias
        var t = p.tablero()
        for u in suyas.dropFirst(mias.count) where t.jugar(u) == nil { return mias }
        return suyas
    }

    private func reanudarCon(_ c: NWConnection, jugadas suyas: [String]) {
        guard var j = juego else { return }
        let vieja = conexion
        conexion = c
        if let vieja, vieja !== c { vieja.cancel() }
        j.partida.jugadas = Self.conciliar(j.partida.jugadas, suyas)
        j.conectada = true
        j.yoProponeTablas = false
        j.rivalProponeTablas = false
        j.aviso = nil
        juego = j
        ultimoRecibido = Date()
        guardar()
        comprobarFinal()
    }

    // MARK: Mensajes

    private func procesar(_ m: MensajeLocal, de c: NWConnection) {
        if c === conexion { ultimoRecibido = Date() }
        switch m {
        case .invitacion(let nombre, let invitadorConBlancas, let id):
            if let j = juego, j.fin == nil {
                enviar(.rechazada, por: c)
                return
            }
            invitacion = InvitacionLocal(nombre: nombre, yoConBlancas: !invitadorConBlancas,
                                         idPartida: id ?? UUID().uuidString, conexion: c)
        case .aceptada(let nombre):
            guard let p = pendiente, p.conexion === c else { return }
            pendiente = nil
            cerrarConexion()
            conexion = c
            empezar(rival: nombre, yoConBlancas: p.conBlancas, id: p.id)
        case .rechazada:
            if pendiente?.conexion === c {
                estado = nil
                let quien = pendiente?.rival ?? String(localized: "El otro dispositivo")
                error = String(localized: "\(quien) no ha aceptado la partida.")
                pendiente = nil
                c.cancel()
            }
        case .jugada(let uci, let total):
            guard c === conexion, var j = juego, j.fin == nil, total == j.partida.jugadas.count + 1 else { return }
            var t = j.partida.tablero()
            guard t.turno != j.miColor, t.jugar(uci) != nil else { return }
            j.partida.jugadas.append(uci)
            if j.yoProponeTablas { j.aviso = String(localized: "\(j.rival) ha seguido jugando sin aceptar las tablas.") }
            else { j.aviso = nil }
            j.yoProponeTablas = false
            juego = j
            guardar()
            comprobarFinal()
        case .abandono:
            guard c === conexion, let j = juego else { return }
            terminar(resultado: j.miColor == .white ? "1-0" : "0-1", texto: String(localized: "\(j.rival) ha abandonado. ¡Has ganado!"))
        case .proponerTablas:
            guard c === conexion, juego?.fin == nil else { return }
            juego?.rivalProponeTablas = true
        case .aceptarTablas:
            guard c === conexion, juego?.yoProponeTablas == true else { return }
            terminar(resultado: "1/2-1/2", texto: String(localized: "Tablas de mutuo acuerdo."))
        case .rechazarTablas:
            guard c === conexion, var j = juego, j.fin == nil, j.yoProponeTablas else { return }
            j.yoProponeTablas = false
            j.aviso = String(localized: "\(j.rival) ha rechazado las tablas. Seguid jugando.")
            juego = j
        case .adios:
            guard c === conexion else { return }
            juego?.rivalSeFue = true
            conexionPerdida()
            guardar()
        case .latido:
            break
        case .reanudar(let id, let nombre, let jugadas):
            guard let j = juego, j.id == id, j.fin == nil, !j.rivalSeFue else {
                enviar(.sinPartida, por: c)
                return
            }
            // Si los dos intentan volver a la vez, se queda el intento del nombre menor.
            if let r = reconexion, r !== c {
                if miNombre < nombre { c.cancel(); return }
                reconexion = nil
                r.cancel()
            }
            reanudarCon(c, jugadas: jugadas)
            enviar(.reanudada(jugadas: juego?.partida.jugadas ?? []))
        case .reanudada(let jugadas):
            guard reconexion === c, juego?.fin == nil else { return }
            reconexion = nil
            reanudarCon(c, jugadas: jugadas)
        case .sinPartida:
            guard reconexion === c else { return }
            reconexion = nil
            c.cancel()
            juego?.rivalSeFue = true
            guardar()
        }
    }

    private func conexionPerdida() {
        let c = conexion
        conexion = nil
        c?.cancel()
        guard juego != nil else { return }
        juego?.conectada = false
        juego?.yoProponeTablas = false
        juego?.rivalProponeTablas = false
    }

    private func cerrarConexion() {
        conexion?.cancel()
        conexion = nil
    }

    private func enviar(_ m: MensajeLocal, por c: NWConnection? = nil) {
        guard let c = c ?? conexion, let cuerpo = try? JSONEncoder().encode(m) else { return }
        let n = UInt32(cuerpo.count)
        var datos = Data([UInt8(n >> 24 & 0xff), UInt8(n >> 16 & 0xff), UInt8(n >> 8 & 0xff), UInt8(n & 0xff)])
        datos.append(cuerpo)
        c.send(content: datos, completion: .contentProcessed { _ in })
    }

    /// Mensajes con 4 bytes de longitud delante.
    private func recibir(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] cabecera, _, _, error in
            guard let cabecera, cabecera.count == 4, error == nil else { return }
            let n = cabecera.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n < 1_000_000 else { return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { cuerpo, _, _, error in
                guard let cuerpo, error == nil else { return }
                Task { @MainActor in
                    // Un mensaje desconocido (de otra versión) se salta sin cortar la conexión.
                    if let m = try? JSONDecoder().decode(MensajeLocal.self, from: cuerpo) { self?.procesar(m, de: c) }
                    self?.recibir(c)
                }
            }
        }
    }
}
