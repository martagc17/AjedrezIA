import Foundation
import CloudKit
import ChessKit
import UserNotifications
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Partidas entre dispositivos de la misma cuenta de Apple a través de iCloud (base privada de CloudKit).
/// Sirven desde cualquier sitio con internet: son por turnos y al otro dispositivo le llega un aviso.
/// (Game Center no deja jugar entre dispositivos con la misma cuenta; «En casa» solo va en la red local.)
struct DispositivoICloud: Identifiable, Hashable {
    let id: String
    let nombre: String
    let visto: Date
}

struct PartidaICloud: Identifiable, Equatable {
    enum Estado: String { case invitada, rechazada, jugando, terminada }

    let id: String
    var blancas: String           // id del dispositivo que lleva blancas
    var negras: String
    var nombreBlancas: String
    var nombreNegras: String
    var jugadas: [String]
    var estado: Estado
    var resultado: String?        // solo si es forzado: abandono o tablas acordadas
    var fin: String?
    var tablasDe: String?         // id del dispositivo que propone tablas
    var tablasRechazadasPor: String?
    var creador: String
    var fecha: Date

    var partida: Partida {
        var p = Partida()
        p.jugadas = jugadas
        p.blancas = nombreBlancas
        p.negras = nombreNegras
        p.resultadoForzado = resultado
        p.fecha = fecha
        return p
    }
    func soyBlancas(_ yo: String) -> Bool { blancas == yo }
    func miColor(_ yo: String) -> Piece.Color { blancas == yo ? .white : .black }
    func rival(_ yo: String) -> String { blancas == yo ? nombreNegras : nombreBlancas }
    func idRival(_ yo: String) -> String { blancas == yo ? negras : blancas }
    func miTurno(_ yo: String) -> Bool { estado == .jugando && partida.tablero().turno == miColor(yo) }
    var terminada: Bool { estado == .terminada }
}

extension PartidaICloud {
    init?(_ r: CKRecord) {
        guard let b = r["blancas"] as? String, let n = r["negras"] as? String else { return nil }
        id = r.recordID.recordName
        blancas = b
        negras = n
        nombreBlancas = r["nombreBlancas"] as? String ?? String(localized: "Blancas")
        nombreNegras = r["nombreNegras"] as? String ?? String(localized: "Negras")
        jugadas = (r["jugadas"] as? String ?? "").split(separator: " ").map(String.init)
        estado = Estado(rawValue: r["estado"] as? String ?? "") ?? .jugando
        resultado = r["resultado"] as? String
        fin = r["fin"] as? String
        tablasDe = r["tablasDe"] as? String
        tablasRechazadasPor = r["tablasRechazadasPor"] as? String
        creador = r["creador"] as? String ?? b
        fecha = r.creationDate ?? .now
    }

    func escribir(en r: CKRecord) {
        r["blancas"] = blancas
        r["negras"] = negras
        r["nombreBlancas"] = nombreBlancas
        r["nombreNegras"] = nombreNegras
        r["jugadas"] = jugadas.joined(separator: " ")
        r["estado"] = estado.rawValue
        r["resultado"] = resultado
        r["fin"] = fin
        r["tablasDe"] = tablasDe
        r["tablasRechazadasPor"] = tablasRechazadasPor
        r["creador"] = creador
    }
}

@MainActor
@Observable
final class PartidasICloud {
    static let compartido = PartidasICloud()
    static let tipoPartida = "PartidaICloud"
    static let tipoDispositivo = "Dispositivo"
    private static let claveID = "icloud.miDispositivo"
    private static let claveArchivadas = "icloud.archivadas"

    var dispositivos: [DispositivoICloud] = []
    var partidas: [PartidaICloud] = []
    var error: String?
    /// Hay sesión de iCloud en este dispositivo.
    var disponible = true
    var cargando = false
    /// Partida que abrir al tocar una notificación.
    var paraAbrir: String?

    /// Identificador de este dispositivo (se crea la primera vez y no cambia).
    let miID: String = {
        if let s = UserDefaults.standard.string(forKey: PartidasICloud.claveID) { return s }
        let s = UUID().uuidString
        UserDefaults.standard.set(s, forKey: PartidasICloud.claveID)
        return s
    }()

    @ObservationIgnored private var enCurso = 0
    @ObservationIgnored private var arrancado = false

    private var base: CKDatabase { CKContainer(identifier: SincroClaves.contenedor).privateCloudDatabase }
    private var miNombre: String { RedLocal.compartido.miNombre }
    private var idRegistroPropio: CKRecord.ID { CKRecord.ID(recordName: "disp-" + miID) }

    // MARK: Arranque

    /// Al abrir la app o volver a ella: se apunta como dispositivo, se suscribe a los avisos y carga las partidas.
    func arrancar() async {
        do {
            disponible = try await CKContainer(identifier: SincroClaves.contenedor).accountStatus() == .available
        } catch {
            disponible = false
        }
        guard disponible else { return }
        await registrarme()
        if !arrancado {
            arrancado = true
            await pedirAvisos()
            await suscribirme()
        }
        await recargar()
    }

    private func registrarme() async {
        let r = (try? await base.record(for: idRegistroPropio)) ?? CKRecord(recordType: Self.tipoDispositivo, recordID: idRegistroPropio)
        if r["nombre"] as? String == miNombre, let v = r["visto"] as? Date, Date().timeIntervalSince(v) < 3600 { return }
        r["nombre"] = miNombre
        r["visto"] = Date()
        _ = try? await base.modifyRecords(saving: [r], deleting: [], savePolicy: .changedKeys)
    }

    private func pedirAvisos() async {
        #if !os(tvOS)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        #endif
        #if os(iOS)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif os(macOS)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// Aviso cuando en una partida se escribe «avisarA = este dispositivo». En el Apple TV no hay
    /// notificaciones: allí la lista se refresca mientras la app está abierta.
    private func suscribirme() async {
        #if !os(tvOS)
        let s = CKQuerySubscription(recordType: Self.tipoPartida,
                                    predicate: NSPredicate(format: "avisarA == %@", miID),
                                    subscriptionID: "avisos-" + miID,
                                    options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let info = CKSubscription.NotificationInfo()
        info.title = "Ajedrez IA"
        info.alertLocalizationKey = "AVISO_ICLOUD"
        info.alertLocalizationArgs = ["aviso"]
        info.soundName = "default"
        s.notificationInfo = info
        _ = try? await base.modifySubscriptions(saving: [s], deleting: [])
        #endif
    }

    // MARK: Cargar

    func recargar() async {
        guard disponible, enCurso == 0 else { return }
        cargando = true
        defer { cargando = false }
        do {
            let todos = CKQuery(recordType: Self.tipoDispositivo, predicate: NSPredicate(value: true))
            let (dres, _) = try await base.records(matching: todos, resultsLimit: 50)
            let haceMucho = Date().addingTimeInterval(-90 * 24 * 3600)
            dispositivos = dres.compactMap { try? $0.1.get() }.compactMap { r -> DispositivoICloud? in
                let nombreRegistro = r.recordID.recordName
                guard nombreRegistro != idRegistroPropio.recordName, nombreRegistro.hasPrefix("disp-"),
                      let n = r["nombre"] as? String else { return nil }
                let visto = r["visto"] as? Date ?? .distantPast
                guard visto > haceMucho else { return nil }
                return DispositivoICloud(id: String(nombreRegistro.dropFirst(5)), nombre: n, visto: visto)
            }
            .sorted { $0.visto > $1.visto }

            let q = CKQuery(recordType: Self.tipoPartida, predicate: NSPredicate(value: true))
            let (pres, _) = try await base.records(matching: q, resultsLimit: 100)
            guard enCurso == 0 else { return }
            partidas = pres.compactMap { try? $0.1.get() }.compactMap(PartidaICloud.init)
                .filter { $0.blancas == miID || $0.negras == miID }
                .sorted { $0.fecha > $1.fecha }
            partidas.forEach(archivarSiTermino)
            error = nil
        } catch {
            self.error = Self.texto(error)
        }
    }

    /// Trae de iCloud una sola partida (mientras está abierta en pantalla).
    func refrescar(_ id: String) async {
        guard enCurso == 0 else { return }
        guard let r = try? await base.record(for: CKRecord.ID(recordName: id)), let p = PartidaICloud(r), enCurso == 0 else { return }
        poner(p)
    }

    private func poner(_ p: PartidaICloud) {
        if let i = partidas.firstIndex(where: { $0.id == p.id }) {
            if partidas[i] != p { partidas[i] = p }
        } else {
            partidas.insert(p, at: 0)
        }
        archivarSiTermino(p)
    }

    private func archivarSiTermino(_ p: PartidaICloud) {
        guard p.terminada, !p.jugadas.isEmpty else { return }
        var hechas = UserDefaults.standard.stringArray(forKey: Self.claveArchivadas) ?? []
        guard !hechas.contains(p.id) else { return }
        hechas.append(p.id)
        UserDefaults.standard.set(hechas, forKey: Self.claveArchivadas)
        Archivo.compartido.guardar(p.partida, titulo: String(localized: "Por iCloud contra \(p.rival(miID))"), colorAlumno: p.miColor(miID).codigo)
    }

    // MARK: Cambiar

    func invitar(_ d: DispositivoICloud, conBlancas: Bool) async -> String? {
        let id = CKRecord.ID(recordName: "partida-" + UUID().uuidString)
        let yo = miNombre
        let p = PartidaICloud(id: id.recordName,
                              blancas: conBlancas ? miID : d.id, negras: conBlancas ? d.id : miID,
                              nombreBlancas: conBlancas ? yo : d.nombre, nombreNegras: conBlancas ? d.nombre : yo,
                              jugadas: [], estado: .invitada, resultado: nil, fin: nil,
                              tablasDe: nil, tablasRechazadasPor: nil, creador: miID, fecha: .now)
        let r = CKRecord(recordType: Self.tipoPartida, recordID: id)
        p.escribir(en: r)
        r["avisarA"] = d.id
        r["aviso"] = conBlancas ? String(localized: "\(yo) te invita a una partida. Juegas con negras.") : String(localized: "\(yo) te invita a una partida. Juegas con blancas.")
        enCurso += 1
        defer { enCurso -= 1 }
        do {
            _ = try await base.modifyRecords(saving: [r], deleting: [], savePolicy: .allKeys)
            poner(p)
            error = nil
            return p.id
        } catch {
            self.error = Self.texto(error)
            return nil
        }
    }

    /// Aplica un cambio a la partida: primero en pantalla y después en iCloud, sobre la versión del servidor.
    /// `cambio` devuelve el texto del aviso para el otro dispositivo, o nil si no hay nada que cambiar.
    @discardableResult
    private func cambiar(_ id: String, _ cambio: (inout PartidaICloud) -> String?) async -> Bool {
        if var local = partidas.first(where: { $0.id == id }), cambio(&local) != nil { poner(local) }
        enCurso += 1
        defer { enCurso -= 1 }
        do {
            let r = try await base.record(for: CKRecord.ID(recordName: id))
            guard var p = PartidaICloud(r) else { return false }
            guard let aviso = cambio(&p) else { poner(p); return false }
            p.escribir(en: r)
            r["avisarA"] = p.idRival(miID)
            r["aviso"] = aviso
            _ = try await base.modifyRecords(saving: [r], deleting: [], savePolicy: .ifServerRecordUnchanged)
            poner(p)
            error = nil
            return true
        } catch {
            self.error = Self.texto(error)
            if let r = try? await base.record(for: CKRecord.ID(recordName: id)), let p = PartidaICloud(r) { poner(p) }
            return false
        }
    }

    func mover(_ id: String, _ uci: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.miTurno(yo) else { return nil }
            var t = p.partida.tablero()
            guard let m = t.jugar(uci) else { return nil }
            let san = m.san
            p.jugadas.append(uci)
            // Mover sin contestar a unas tablas del rival es rechazarlas.
            p.tablasRechazadasPor = (p.tablasDe != nil && p.tablasDe != yo) ? yo : nil
            p.tablasDe = nil
            if let f = p.partida.tablero().descripcionFinal {
                p.estado = .terminada
                p.fin = f
                return String(localized: "\(nombre) ha jugado \(san). \(f)")
            }
            return String(localized: "\(nombre) ha jugado \(san). Te toca.")
        }
    }

    func aceptarInvitacion(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .invitada, p.creador != yo else { return nil }
            p.estado = .jugando
            return p.soyBlancas(yo) ? String(localized: "\(nombre) ha aceptado la partida.") : String(localized: "\(nombre) ha aceptado la partida. Te toca mover.")
        }
    }

    func rechazarInvitacion(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .invitada, p.creador != yo else { return nil }
            p.estado = .rechazada
            return String(localized: "\(nombre) no ha aceptado la partida.")
        }
    }

    func proponerTablas(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .jugando, p.tablasDe == nil else { return nil }
            p.tablasDe = yo
            p.tablasRechazadasPor = nil
            return String(localized: "\(nombre) te propone tablas.")
        }
    }

    func aceptarTablas(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .jugando, let d = p.tablasDe, d != yo else { return nil }
            p.estado = .terminada
            p.resultado = "1/2-1/2"
            p.fin = String(localized: "Tablas de mutuo acuerdo.")
            p.tablasDe = nil
            return String(localized: "\(nombre) ha aceptado las tablas.")
        }
    }

    func rechazarTablas(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .jugando, let d = p.tablasDe, d != yo else { return nil }
            p.tablasDe = nil
            p.tablasRechazadasPor = yo
            return String(localized: "\(nombre) ha rechazado las tablas.")
        }
    }

    func abandonar(_ id: String) async {
        let yo = miID, nombre = miNombre
        await cambiar(id) { p in
            guard p.estado == .jugando || p.estado == .invitada else { return nil }
            p.estado = .terminada
            p.resultado = p.soyBlancas(yo) ? "0-1" : "1-0"
            p.fin = String(localized: "\(nombre) ha abandonado.")
            p.tablasDe = nil
            return String(localized: "\(nombre) ha abandonado. ¡Has ganado!")
        }
    }

    /// Borra la partida de iCloud (para los dos dispositivos). Las terminadas ya están en el archivo.
    func borrar(_ id: String) async {
        partidas.removeAll { $0.id == id }
        enCurso += 1
        defer { enCurso -= 1 }
        do {
            _ = try await base.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: id)])
        } catch {
            self.error = Self.texto(error)
        }
    }

    private static func texto(_ e: Error) -> String {
        if let ck = e as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure: return String(localized: "Sin conexión a internet.")
            case .notAuthenticated: return String(localized: "Inicia sesión en iCloud en este dispositivo.")
            case .serverRecordChanged: return String(localized: "La partida ha cambiado en el otro dispositivo. Vuelve a intentarlo.")
            case .quotaExceeded: return String(localized: "Tu iCloud está lleno.")
            default: break
            }
        }
        return "iCloud: \(e.localizedDescription)"
    }
}

#if !os(tvOS)
/// Notificaciones de las partidas por iCloud: con la app abierta se muestran y se recarga la lista;
/// al tocarlas se abre la partida.
final class AvisosICloud: NSObject, UNUserNotificationCenterDelegate {
    static let compartido = AvisosICloud()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await PartidasICloud.compartido.recargar()
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = (CKNotification(fromRemoteNotificationDictionary: info) as? CKQueryNotification)?.recordID?.recordName
        await PartidasICloud.compartido.recargar()
        if let id { await MainActor.run { PartidasICloud.compartido.paraAbrir = id } }
    }
}
#endif
