import Foundation
#if canImport(FoundationModels) && !os(tvOS)
import FoundationModels
#endif

enum ProveedorIA: String, CaseIterable, Identifiable, Codable {
    case apple, anthropic, openai, gemini

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .anthropic: "Claude (Anthropic)"
        case .openai: "ChatGPT (OpenAI)"
        case .gemini: "Gemini (Google)"
        }
    }

    var detalle: String {
        switch self {
        case .apple: String(localized: "En el propio dispositivo: gratis, sin clave y sin enviar nada. Es menos capaz que los demás.")
        case .anthropic: String(localized: "Necesita una clave de API de la consola de Claude.")
        case .openai: String(localized: "Necesita una clave de API de platform.openai.com.")
        case .gemini: String(localized: "Necesita una clave de API de Google AI Studio.")
        }
    }

    var icono: String {
        switch self {
        case .apple: "apple.intelligence"
        case .anthropic: "sparkle"
        case .openai: "bubble.left.and.text.bubble.right"
        case .gemini: "diamond"
        }
    }

    var modeloPorDefecto: String {
        switch self {
        case .apple: String(localized: "En el dispositivo")
        case .anthropic: "claude-sonnet-5-5"
        case .openai: "gpt-5.6-terra"
        case .gemini: "gemini-flash-latest"
        }
    }

    var urlBase: String {
        switch self {
        case .apple: ""
        case .anthropic: "https://api.anthropic.com/v1"
        case .openai: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    var paginaClaves: URL? {
        switch self {
        case .apple: nil
        case .anthropic: URL(string: "https://console.anthropic.com/settings/keys")
        case .openai: URL(string: "https://platform.openai.com/api-keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        }
    }

    var necesitaClave: Bool { self != .apple }

    // MARK: Permiso para enviar datos (guía 5.1.2(i) de la App Store)

    /// Empresa a la que se mandan los datos.
    var empresa: String {
        switch self {
        case .apple: "Apple"
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .gemini: "Google"
        }
    }

    /// Lo que se le explica al alumno antes de mandar nada a una IA de fuera.
    var textoPermiso: String {
        String(localized: "Para contestar, Ajedrez IA enviará a \(empresa) (\(nombre)) la posición del tablero, las jugadas de la partida, el análisis de Stockfish y lo que escribas o pidas al profesor. No se envía tu nombre, tu cuenta ni datos del dispositivo. \(empresa) lo trata según su propia política de privacidad. Puedes retirar el permiso en Ajustes › \(nombre).")
    }

    private var clavePermiso: String { "ia.permiso.\(rawValue)" }

    /// Si el alumno ha dado permiso para enviar datos a este proveedor (en este dispositivo).
    /// Apple Intelligence funciona en el propio aparato y no lo necesita.
    var permitido: Bool {
        get { !necesitaClave || UserDefaults.standard.bool(forKey: clavePermiso) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: clavePermiso) }
    }

    /// Proveedores que se pueden elegir en este dispositivo.
    static var disponiblesAqui: [ProveedorIA] {
        #if os(tvOS)
        return [.anthropic, .openai, .gemini]
        #else
        return allCases
        #endif
    }

    // MARK: Configuración

    private var claveModelo: String { "ia.modelo.\(rawValue)" }

    /// El modelo se guarda en el almacén clave-valor de iCloud, así que también se comparte.
    var modelo: String {
        get {
            let m = (NSUbiquitousKeyValueStore.default.string(forKey: claveModelo)
                     ?? UserDefaults.standard.string(forKey: claveModelo) ?? "").trimmingCharacters(in: .whitespaces)
            return m.isEmpty ? modeloPorDefecto : m
        }
        nonmutating set {
            UserDefaults.standard.set(newValue, forKey: claveModelo)
            NSUbiquitousKeyValueStore.default.set(newValue, forKey: claveModelo)
            Llavero.avisarCambio()
        }
    }

    var clave: String {
        get { Llavero.leer(cuenta) ?? "" }
        nonmutating set {
            Llavero.guardar(newValue, cuenta: cuenta)
            Task { await SincroClaves.compartido.subir(cuenta: cuenta, valor: newValue) }
        }
    }

    var cuenta: String { "clave.\(rawValue)" }

    var configurado: Bool {
        self == .apple ? ServicioIA.appleDisponible : !clave.isEmpty
    }

    static let claveActual = "ia.proveedor"

    static var actual: ProveedorIA {
        let guardado = ProveedorIA(rawValue: UserDefaults.standard.string(forKey: claveActual) ?? "")
        if let guardado, disponiblesAqui.contains(guardado) { return guardado }
        // Si no hay ninguno elegido: el primero que esté configurado.
        return disponiblesAqui.first { $0 != .apple && $0.configurado }
            ?? (ServicioIA.appleDisponible ? .apple : (disponiblesAqui.first ?? .anthropic))
    }
}

struct MensajeIA: Identifiable, Equatable, Codable {
    enum Rol: String, Codable { case usuario, asistente }
    var id = UUID()
    var rol: Rol
    var texto: String
}

struct PeticionIA {
    var sistema: String
    var mensajes: [MensajeIA]
    var maxTokens: Int = 3000
}

enum ErrorIA: LocalizedError {
    case sinClave(ProveedorIA)
    case sinPermiso(ProveedorIA)
    case noDisponible(String)
    case respuesta(String)
    case vacia

    var errorDescription: String? {
        switch self {
        case .sinClave(let p): String(localized: "Falta la clave de API de \(p.nombre). Ponla en Ajustes › Inteligencia artificial.")
        case .sinPermiso(let p): String(localized: "No se ha enviado nada a \(p.empresa) porque no has dado permiso. Puedes darlo en Ajustes › \(p.nombre) o usar otro proveedor.")
        case .noDisponible(let m): m
        case .respuesta(let m): m
        case .vacia: String(localized: "La IA no devolvió ninguna respuesta.")
        }
    }
}

enum ServicioIA {

    static var appleDisponible: Bool {
        #if canImport(FoundationModels) && !os(tvOS)
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
        #else
        return false
        #endif
    }

    static var motivoAppleNoDisponible: String {
        #if canImport(FoundationModels) && !os(tvOS)
        if case .unavailable(let motivo) = SystemLanguageModel.default.availability {
            return String(localized: "Apple Intelligence no está disponible ahora (\(String(describing: motivo))). Comprueba que está activada en Ajustes › Apple Intelligence y Siri.")
        }
        return ""
        #else
        return String(localized: "Apple Intelligence no está disponible en este dispositivo.")
        #endif
    }

    static func enviar(_ p: PeticionIA, proveedor: ProveedorIA = .actual) async throws -> String {
        if proveedor.necesitaClave && proveedor.clave.isEmpty { throw ErrorIA.sinClave(proveedor) }
        if !proveedor.permitido { throw ErrorIA.sinPermiso(proveedor) }
        let texto: String
        switch proveedor {
        case .apple: texto = try await apple(p)
        case .openai: texto = try await openai(p, proveedor: proveedor)
        case .anthropic: texto = try await anthropic(p, proveedor: proveedor)
        case .gemini: texto = try await gemini(p, proveedor: proveedor)
        }
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { throw ErrorIA.vacia }
        return limpio
    }

    // MARK: - Apple Intelligence

    private static func apple(_ p: PeticionIA) async throws -> String {
        #if canImport(FoundationModels) && !os(tvOS)
        if case .unavailable = SystemLanguageModel.default.availability {
            throw ErrorIA.noDisponible(motivoAppleNoDisponible)
        }
        // El modelo del dispositivo es pequeño: se le quita el dibujo del tablero y la lista de jugadas
        // (tiende a copiarlos) y se le deja lo esencial: la FEN y el análisis de Stockfish.
        let conversacion = p.mensajes.suffix(4).map { ($0.rol == .usuario ? "Alumno: " : "Profesor: ") + compactar($0.texto) }
            .joined(separator: "\n\n")
        let prompt = """
        Eres un profesor de ajedrez. Responde en español, en 2 a 5 frases, con tus propias palabras.
        No copies la posición, la FEN, el tablero ni listas de jugadas: explica solo la idea.
        Confía en el análisis de Stockfish y no inventes jugadas.

        \(String(conversacion.suffix(4000)))
        """
        // Los filtros normales confunden el vocabulario del ajedrez («ataque», «mate», «capturar»…) con violencia.
        let modelo = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
        let sesion = LanguageModelSession(model: modelo)
        do {
            let respuesta = try await sesion.respond(to: prompt)
            return respuesta.content
        } catch let e as LanguageModelSession.GenerationError {
            if case .guardrailViolation = e {
                throw ErrorIA.noDisponible(String(localized: "Apple Intelligence ha bloqueado la respuesta con sus filtros (a veces confunde «ataque» o «mate» con violencia). Vuelve a intentarlo o usa Claude, ChatGPT o Gemini en Ajustes."))
            }
            throw e
        }
        #else
        throw ErrorIA.noDisponible(motivoAppleNoDisponible)
        #endif
    }

    /// Quita del contexto lo que confunde al modelo pequeño de Apple.
    private static func compactar(_ texto: String) -> String {
        texto.components(separatedBy: "\n").filter { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("Jugadas legales") { return false }
            if t == "a b c d e f g h" { return false }
            if let c = t.first, c.isNumber, t.count > 2, t.dropFirst().first == " " { return false }   // filas del dibujo
            return true
        }.joined(separator: "\n")
    }

    // MARK: - OpenAI

    private static func openai(_ p: PeticionIA, proveedor: ProveedorIA) async throws -> String {
        var mensajes: [[String: Any]] = [["role": "system", "content": p.sistema]]
        for m in p.mensajes {
            mensajes.append(["role": m.rol == .usuario ? "user" : "assistant", "content": m.texto])
        }
        let cuerpo: [String: Any] = ["model": proveedor.modelo, "messages": mensajes]
        let cabeceras = ["Content-Type": "application/json", "Authorization": "Bearer \(proveedor.clave)"]
        let json = try await llamar(proveedor.urlBase + "/chat/completions", cuerpo: cuerpo, cabeceras: cabeceras)
        guard let opciones = json["choices"] as? [[String: Any]],
              let mensaje = opciones.first?["message"] as? [String: Any] else {
            throw ErrorIA.respuesta(String(localized: "Respuesta inesperada de \(proveedor.nombre)."))
        }
        if let texto = mensaje["content"] as? String { return texto }
        if let partes = mensaje["content"] as? [[String: Any]] {
            return partes.compactMap { $0["text"] as? String }.joined()
        }
        throw ErrorIA.vacia
    }

    // MARK: - Anthropic (Claude)

    private static func anthropic(_ p: PeticionIA, proveedor: ProveedorIA) async throws -> String {
        let mensajes: [[String: Any]] = p.mensajes.map {
            ["role": $0.rol == .usuario ? "user" : "assistant", "content": $0.texto]
        }
        let cuerpo: [String: Any] = [
            "model": proveedor.modelo,
            "max_tokens": p.maxTokens,
            "system": p.sistema,
            "messages": mensajes,
        ]
        let cabeceras = [
            "Content-Type": "application/json",
            "x-api-key": proveedor.clave,
            "anthropic-version": "2023-06-01",
        ]
        let json = try await llamar(proveedor.urlBase + "/messages", cuerpo: cuerpo, cabeceras: cabeceras)
        guard let bloques = json["content"] as? [[String: Any]] else {
            throw ErrorIA.respuesta(String(localized: "Respuesta inesperada de \("Claude")."))
        }
        return bloques.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
    }

    // MARK: - Google Gemini

    private static func gemini(_ p: PeticionIA, proveedor: ProveedorIA) async throws -> String {
        let contenidos: [[String: Any]] = p.mensajes.map {
            ["role": $0.rol == .usuario ? "user" : "model", "parts": [["text": $0.texto]]]
        }
        let sistema: [String: Any] = ["parts": [["text": p.sistema]]]
        let cuerpo: [String: Any] = ["system_instruction": sistema, "contents": contenidos]
        let modelo = proveedor.modelo.hasPrefix("models/") ? String(proveedor.modelo.dropFirst(7)) : proveedor.modelo
        let cabeceras = ["Content-Type": "application/json", "x-goog-api-key": proveedor.clave]
        let json = try await llamar(proveedor.urlBase + "/models/\(modelo):generateContent", cuerpo: cuerpo, cabeceras: cabeceras)
        guard let candidatos = json["candidates"] as? [[String: Any]],
              let contenido = candidatos.first?["content"] as? [String: Any],
              let trozos = contenido["parts"] as? [[String: Any]] else {
            if let bloqueo = (json["promptFeedback"] as? [String: Any])?["blockReason"] as? String {
                throw ErrorIA.respuesta(String(localized: "Gemini no ha respondido (\(bloqueo))."))
            }
            throw ErrorIA.respuesta(String(localized: "Respuesta inesperada de \("Gemini")."))
        }
        return trozos.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
    }

    // MARK: - Lista de modelos

    static func modelos(_ proveedor: ProveedorIA) async throws -> [String] {
        switch proveedor {
        case .apple:
            return []
        case .openai:
            let json = try await llamar(proveedor.urlBase + "/models", cuerpo: nil,
                                        cabeceras: ["Authorization": "Bearer \(proveedor.clave)"])
            let datos = json["data"] as? [[String: Any]] ?? []
            return datos.compactMap { $0["id"] as? String }.filter { $0.hasPrefix("gpt") || $0.hasPrefix("o") }.sorted()
        case .anthropic:
            let json = try await llamar(proveedor.urlBase + "/models?limit=100", cuerpo: nil,
                                        cabeceras: ["x-api-key": proveedor.clave, "anthropic-version": "2023-06-01"])
            let datos = json["data"] as? [[String: Any]] ?? []
            return datos.compactMap { $0["id"] as? String }
        case .gemini:
            let json = try await llamar(proveedor.urlBase + "/models?pageSize=200", cuerpo: nil,
                                        cabeceras: ["x-goog-api-key": proveedor.clave])
            let lista = json["models"] as? [[String: Any]] ?? []
            return lista.filter { (($0["supportedGenerationMethods"] as? [String]) ?? []).contains("generateContent") }
                .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
                .sorted()
        }
    }

    // MARK: - Red

    private static func llamar(_ direccion: String, cuerpo: [String: Any]?, cabeceras: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: direccion) else { throw ErrorIA.respuesta(String(localized: "Dirección no válida: \(direccion)")) }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 120
        if let cuerpo {
            peticion.httpMethod = "POST"
            peticion.httpBody = try JSONSerialization.data(withJSONObject: cuerpo)
        }
        for (k, v) in cabeceras { peticion.setValue(v, forHTTPHeaderField: k) }

        let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
        let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any] ?? [:]
        guard (200..<300).contains(codigo) else {
            var mensaje = ""
            if let error = json["error"] as? [String: Any] { mensaje = error["message"] as? String ?? "" }
            else if let error = json["error"] as? String { mensaje = error }
            else if let m = json["message"] as? String { mensaje = m }
            if mensaje.isEmpty { mensaje = String(data: datos.prefix(300), encoding: .utf8) ?? "" }
            switch codigo {
            case 401, 403: throw ErrorIA.respuesta(String(localized: "La clave de API no es válida o no tiene permiso (\(codigo)). \(mensaje)"))
            case 404: throw ErrorIA.respuesta(String(localized: "No existe el modelo (404). Revisa el modelo en Ajustes. \(mensaje)"))
            case 429: throw ErrorIA.respuesta(String(localized: "Límite de uso o saldo agotado (429). \(mensaje)"))
            default: throw ErrorIA.respuesta(String(localized: "Error \(codigo): \(mensaje)"))
            }
        }
        return json
    }
}
