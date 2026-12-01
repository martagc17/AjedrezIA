import Foundation
import Observation

/// Progreso del alumno. Se guarda en el almacén clave-valor de iCloud para tenerlo igual
/// en el iPhone, el iPad, el Mac y el Apple TV.
@MainActor
@Observable
final class Progreso {
    static let compartido = Progreso()

    private let nube = NSUbiquitousKeyValueStore.default
    private let local = UserDefaults.standard

    var eloProblemas: Double = 1000 { didSet { guardar("eloProblemas", eloProblemas) } }
    var problemasResueltos: Int = 0 { didSet { guardar("problemasResueltos", problemasResueltos) } }
    var problemasFallados: Int = 0 { didSet { guardar("problemasFallados", problemasFallados) } }
    var rachaProblemas: Int = 0 { didSet { guardar("rachaProblemas", rachaProblemas) } }
    var mejorRacha: Int = 0 { didSet { guardar("mejorRacha", mejorRacha) } }
    var leccionesHechas: [String] = [] { didSet { guardar("leccionesHechas", leccionesHechas) } }
    var aperturasDominadas: [String: Int] = [:] { didSet { guardar("aperturasDominadas", aperturasDominadas) } }
    var aperturasFavoritas: [String] = [] { didSet { guardar("aperturasFavoritas", aperturasFavoritas) } }
    var victoriasPorNivel: [String: Int] = [:] { didSet { guardar("victoriasPorNivel", victoriasPorNivel) } }
    var problemasRecientes: [String] = [] { didSet { guardar("problemasRecientes", problemasRecientes) } }

    private var cargando = false

    private init() {
        cargar()
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: nube, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cargar() }
        }
        nube.synchronize()
    }

    private func valor(_ k: String) -> Any? { nube.object(forKey: k) ?? local.object(forKey: k) }

    private func cargar() {
        cargando = true
        defer { cargando = false }
        eloProblemas = valor("eloProblemas") as? Double ?? 1000
        problemasResueltos = valor("problemasResueltos") as? Int ?? 0
        problemasFallados = valor("problemasFallados") as? Int ?? 0
        rachaProblemas = valor("rachaProblemas") as? Int ?? 0
        mejorRacha = valor("mejorRacha") as? Int ?? 0
        leccionesHechas = valor("leccionesHechas") as? [String] ?? []
        aperturasDominadas = valor("aperturasDominadas") as? [String: Int] ?? [:]
        aperturasFavoritas = valor("aperturasFavoritas") as? [String] ?? []
        victoriasPorNivel = valor("victoriasPorNivel") as? [String: Int] ?? [:]
        problemasRecientes = valor("problemasRecientes") as? [String] ?? []
    }

    private func guardar(_ k: String, _ v: Any) {
        guard !cargando else { return }
        nube.set(v, forKey: k)
        local.set(v, forKey: k)
    }

    // MARK: Problemas

    /// Actualiza la valoración (Elo) después de un problema.
    func registrarProblema(_ p: Problema, acierto: Bool) {
        let esperado = 1 / (1 + pow(10, (Double(p.r) - eloProblemas) / 400))
        let k: Double = (problemasResueltos + problemasFallados) < 30 ? 40 : 20
        eloProblemas = max(400, eloProblemas + k * ((acierto ? 1 : 0) - esperado))
        if acierto {
            problemasResueltos += 1
            rachaProblemas += 1
            mejorRacha = max(mejorRacha, rachaProblemas)
        } else {
            problemasFallados += 1
            rachaProblemas = 0
        }
        problemasRecientes = Array(([p.id] + problemasRecientes).prefix(400))
    }

    func siguienteProblema(tema: String?) -> Problema? {
        let recientes = Set(problemasRecientes)
        let todos = Biblioteca.problemas.filter { tema == nil || $0.temas.contains(tema!) }
        for margen in [100, 200, 350, 600, 3000] {
            let candidatos = todos.filter { abs(Double($0.r) - eloProblemas) <= Double(margen) && !recientes.contains($0.id) }
            if let p = candidatos.randomElement() { return p }
        }
        return todos.randomElement()
    }

    // MARK: Lecciones y aperturas

    func completarLeccion(_ id: String) {
        if !leccionesHechas.contains(id) { leccionesHechas.append(id) }
    }

    func registrarApertura(_ id: String, perfecta: Bool) {
        aperturasDominadas[id] = max(0, (aperturasDominadas[id] ?? 0) + (perfecta ? 1 : -1))
    }

    func alternarFavorita(_ id: String) {
        if let i = aperturasFavoritas.firstIndex(of: id) { aperturasFavoritas.remove(at: i) }
        else { aperturasFavoritas.append(id) }
    }

    func registrarVictoria(nivel: Int) {
        victoriasPorNivel["\(nivel)", default: 0] += 1
    }
}

/// Partidas jugadas, guardadas en este dispositivo para poder analizarlas.
@MainActor
@Observable
final class Archivo {
    static let compartido = Archivo()

    struct Guardada: Codable, Identifiable, Hashable {
        var id = UUID()
        var partida: Partida
        var titulo: String
        var colorAlumno: String?    // "w" / "b"

        static func == (a: Guardada, b: Guardada) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }
    }

    private(set) var partidas: [Guardada] = []

    private var url: URL {
        #if os(tvOS)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]   // tvOS no tiene almacenamiento permanente
        #else
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #endif
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("partidas.json")
    }

    private init() {
        if let d = try? Data(contentsOf: url), let p = try? JSONDecoder().decode([Guardada].self, from: d) { partidas = p }
    }

    func guardar(_ p: Partida, titulo: String, colorAlumno: String?) {
        guard !p.jugadas.isEmpty else { return }
        partidas.insert(Guardada(partida: p, titulo: titulo, colorAlumno: colorAlumno), at: 0)
        if partidas.count > 200 { partidas.removeLast(partidas.count - 200) }
        escribir()
    }

    func borrar(_ ids: Set<UUID>) {
        partidas.removeAll { ids.contains($0.id) }
        escribir()
    }

    private func escribir() {
        if let d = try? JSONEncoder().encode(partidas) { try? d.write(to: url, options: .atomic) }
    }
}
