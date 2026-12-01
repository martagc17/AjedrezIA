import Foundation
@preconcurrency import GameKit
import Observation
import ChessKit
#if os(macOS)
import AppKit
typealias VCPlataforma = NSViewController
#else
import UIKit
typealias VCPlataforma = UIViewController
#endif

/// Lo que viaja en cada turno de Game Center.
struct DatosOnline: Codable {
    var version = 1
    var partida: Partida
    var idBlancas: String
    var tablasPropuestasPor: String?
    /// Quien mueve rechazó (o no aceptó) las tablas que le propusieron.
    var tablasRechazadas: Bool?
    var fin: String?      // "abandono", "tablas", "mate"…
}

/// Presenta pantallas de Game Center (inicio de sesión, buscar rival) por encima de la app.
@MainActor
enum Presentador {
    static func presentar(_ vc: VCPlataforma) {
        #if os(macOS)
        if let ventana = NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first,
           let raiz = ventana.contentViewController {
            raiz.presentAsSheet(vc)
        }
        #else
        let escenas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let ventanas = escenas.flatMap { $0.windows }
        var arriba = (ventanas.first { $0.isKeyWindow } ?? ventanas.first)?.rootViewController
        while let p = arriba?.presentedViewController { arriba = p }
        arriba?.present(vc, animated: true)
        #endif
    }

    static func cerrar(_ vc: VCPlataforma) {
        #if os(macOS)
        vc.dismiss(nil)
        #else
        vc.dismiss(animated: true)
        #endif
    }
}

@MainActor
@Observable
final class GameCenter: NSObject {
    static let compartido = GameCenter()

    var autenticado = false
    var nombreJugador = ""
    var error: String?
    var partidas: [GKTurnBasedMatch] = []
    var cargando = false
    /// Partida que hay que abrir en pantalla (al crearla o al tocar una notificación).
    var partidaParaAbrir: GKTurnBasedMatch?
    /// Cambia cada vez que llega un turno, para refrescar la partida abierta.
    var revision = 0
    @ObservationIgnored private var buscador: VCPlataforma?

    var miID: String { GKLocalPlayer.local.gamePlayerID }

    func autenticar() {
        GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
            Task { @MainActor in
                guard let self else { return }
                if let vc {
                    Presentador.presentar(vc)
                    return
                }
                self.autenticado = GKLocalPlayer.local.isAuthenticated
                if self.autenticado {
                    self.nombreJugador = GKLocalPlayer.local.displayName
                    self.error = nil
                    GKLocalPlayer.local.unregisterAllListeners()
                    GKLocalPlayer.local.register(self)
                    await self.recargar()
                } else if let error {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func recargar() async {
        guard autenticado else { return }
        cargando = true
        defer { cargando = false }
        do {
            let lista: [GKTurnBasedMatch] = try await withCheckedThrowingContinuation { c in
                GKTurnBasedMatch.loadMatches { m, e in
                    if let e { c.resume(throwing: e) } else { c.resume(returning: m ?? []) }
                }
            }
            partidas = lista.sorted { a, b in
                let ta = esMiTurno(a), tb = esMiTurno(b)
                if ta != tb { return ta }
                return (a.creationDate) > (b.creationDate)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func nuevaPartida() {
        let peticion = GKMatchRequest()
        peticion.minPlayers = 2
        peticion.maxPlayers = 2
        peticion.inviteMessage = String(localized: "¿Echamos una partida de ajedrez?")
        #if os(tvOS)
        // En el Apple TV se busca rival automáticamente.
        GKTurnBasedMatch.find(for: peticion) { [weak self] m, e in
            Task { @MainActor in
                if let m { self?.partidaParaAbrir = m; await self?.recargar() }
                if let e { self?.error = e.localizedDescription }
            }
        }
        #else
        let vc = GKTurnBasedMatchmakerViewController(matchRequest: peticion)
        vc.turnBasedMatchmakerDelegate = self
        vc.showExistingMatches = false
        buscador = vc
        Presentador.presentar(vc)
        #endif
    }

    // MARK: Ayudas

    func esMiTurno(_ m: GKTurnBasedMatch) -> Bool {
        m.status == .open && m.currentParticipant?.player?.gamePlayerID == miID
    }

    func rival(_ m: GKTurnBasedMatch) -> GKTurnBasedParticipant? {
        m.participants.first { $0.player?.gamePlayerID != miID }
    }

    func nombreRival(_ m: GKTurnBasedMatch) -> String {
        rival(m)?.player?.displayName ?? String(localized: "Buscando rival…")
    }

    func cargarDatos(_ m: GKTurnBasedMatch) async throws -> DatosOnline? {
        let datos: Data? = try await withCheckedThrowingContinuation { c in
            m.loadMatchData { d, e in
                if let e { c.resume(throwing: e) } else { c.resume(returning: d) }
            }
        }
        guard let datos, !datos.isEmpty else { return nil }
        return try JSONDecoder().decode(DatosOnline.self, from: datos)
    }

    /// Recarga la partida desde Game Center (para tener el estado más reciente).
    func refrescar(_ m: GKTurnBasedMatch) async -> GKTurnBasedMatch {
        await withCheckedContinuation { c in
            GKTurnBasedMatch.load(withID: m.matchID) { nueva, _ in c.resume(returning: nueva ?? m) }
        }
    }

    /// Envía el turno. Si la partida ha terminado, la cierra con el resultado.
    func enviar(_ datos: DatosOnline, en m: GKTurnBasedMatch) async throws {
        let data = try JSONEncoder().encode(datos)
        if let resultado = datos.partida.resultado {
            fijarResultados(resultado, idBlancas: datos.idBlancas, en: m)
            try await sinValor { m.endMatchInTurn(withMatch: data, completionHandler: $0) }
        } else {
            let otros = m.participants.filter { $0.player?.gamePlayerID != miID }
            try await sinValor { m.endTurn(withNextParticipants: otros, turnTimeout: GKTurnTimeoutDefault, match: data, completionHandler: $0) }
        }
        await recargar()
    }

    /// Abandonar: si es mi turno se cierra la partida; si no, se sale fuera de turno.
    func abandonar(_ datos: DatosOnline?, en m: GKTurnBasedMatch) async throws {
        if esMiTurno(m), var d = datos {
            let soyBlancas = d.idBlancas == miID
            d.partida.resultadoForzado = soyBlancas ? "0-1" : "1-0"
            d.fin = "abandono"
            let data = try JSONEncoder().encode(d)
            for p in m.participants {
                p.matchOutcome = p.player?.gamePlayerID == miID ? .lost : .won
            }
            try await sinValor { m.endMatchInTurn(withMatch: data, completionHandler: $0) }
        } else if esMiTurno(m) {
            let otros = m.participants.filter { $0.player?.gamePlayerID != miID }
            try await sinValor {
                m.participantQuitInTurn(with: .quit, nextParticipants: otros, turnTimeout: GKTurnTimeoutDefault,
                                        match: m.matchData ?? Data(), completionHandler: $0)
            }
        } else {
            try await sinValor { m.participantQuitOutOfTurn(with: .quit, withCompletionHandler: $0) }
        }
        await recargar()
    }

    /// Si el rival se ha ido y me toca, cierro la partida dándome la victoria.
    func cerrarSiRivalSeFue(_ datos: DatosOnline?, en m: GKTurnBasedMatch) async {
        guard esMiTurno(m), let r = rival(m), r.matchOutcome == .quit || r.matchOutcome == .lost || r.matchOutcome == .timeExpired else { return }
        var d = datos ?? DatosOnline(partida: Partida(), idBlancas: miID)
        let soyBlancas = d.idBlancas == miID
        d.partida.resultadoForzado = soyBlancas ? "1-0" : "0-1"
        d.fin = "abandono"
        for p in m.participants where p.player?.gamePlayerID == miID { p.matchOutcome = .won }
        if let data = try? JSONEncoder().encode(d) {
            try? await sinValor { m.endMatchInTurn(withMatch: data, completionHandler: $0) }
        }
        await recargar()
    }

    func borrar(_ m: GKTurnBasedMatch) async {
        try? await sinValor { m.remove(completionHandler: $0) }
        await recargar()
    }

    private func fijarResultados(_ resultado: String, idBlancas: String, en m: GKTurnBasedMatch) {
        for p in m.participants {
            let blancas = p.player?.gamePlayerID == idBlancas
            switch resultado {
            case "1-0": p.matchOutcome = blancas ? .won : .lost
            case "0-1": p.matchOutcome = blancas ? .lost : .won
            default: p.matchOutcome = .tied
            }
        }
    }

    private func sinValor(_ llamada: (@escaping (Error?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            llamada { e in
                if let e { c.resume(throwing: e) } else { c.resume() }
            }
        }
    }
}

// MARK: - Avisos de Game Center

extension GameCenter: GKLocalPlayerListener {
    nonisolated func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        Task { @MainActor in
            if didBecomeActive {
                if let b = self.buscador { Presentador.cerrar(b); self.buscador = nil }
                self.partidaParaAbrir = match
            }
            self.revision += 1
            await self.recargar()
        }
    }

    nonisolated func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        Task { @MainActor in
            self.revision += 1
            await self.recargar()
        }
    }

    nonisolated func player(_ player: GKPlayer, wantsToQuitMatch match: GKTurnBasedMatch) {
        Task { @MainActor in
            try? await self.abandonar(try? await self.cargarDatos(match), en: match)
        }
    }
}

#if !os(tvOS)
extension GameCenter: GKTurnBasedMatchmakerViewControllerDelegate {
    nonisolated func turnBasedMatchmakerViewControllerWasCancelled(_ viewController: GKTurnBasedMatchmakerViewController) {
        Task { @MainActor in
            Presentador.cerrar(viewController)
            self.buscador = nil
        }
    }

    nonisolated func turnBasedMatchmakerViewController(_ viewController: GKTurnBasedMatchmakerViewController, didFailWithError error: Error) {
        Task { @MainActor in
            Presentador.cerrar(viewController)
            self.buscador = nil
            self.error = error.localizedDescription
        }
    }
}
#endif
