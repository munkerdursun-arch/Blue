import Foundation

/// IA locale et gratuite : un modèle open source exécuté par Ollama sur le Mac
/// (http://127.0.0.1:11434). Beaucoup plus capable que le modèle d'Apple Intelligence
/// (fenêtre de lecture de 32 000 jetons au lieu de ~4 000), et rien ne quitte le Mac.
///
/// Sur iPhone, Ollama n'existe pas : les notes de l'iPhone sont résumées d'abord avec
/// Apple Intelligence, puis améliorées par le Mac quand elles y arrivent (iCloud).
enum LocalLLM {
    static let baseURL = URL(string: "http://127.0.0.1:11434")!
    static let defaultModel = "gemma4:12b"

    /// Dernier état connu (mis à jour par `refresh()`), lu par les vues sans attendre.
    private(set) static var isReady = false
    private(set) static var statusText = "Non vérifiée"

    static var model: String {
        let m = AppSettings.localModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return m.isEmpty ? defaultModel : m
    }

    /// Vérifie qu'Ollama répond et que le modèle est téléchargé. Rapide (≤ 2 s).
    @discardableResult
    static func refresh() async -> Bool {
        #if os(macOS)
        guard AppSettings.aiEngine != .apple else {
            isReady = false
            statusText = "Désactivée (Apple Intelligence choisi)"
            return false
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 2
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            struct Tags: Decodable { struct M: Decodable { let name: String }; let models: [M] }
            let names = (try JSONDecoder().decode(Tags.self, from: data)).models.map(\.name)
            let wanted = model
            let found = names.contains { $0 == wanted || $0 == wanted + ":latest" || $0.hasPrefix(wanted + ":") && !wanted.contains(":") }
            isReady = found
            statusText = found ? "Prête : \(wanted)" : "Ollama est lancé mais le modèle « \(wanted) » n'est pas téléchargé (Terminal : ollama pull \(wanted))."
            return found
        } catch {
            isReady = false
            statusText = "Ollama ne répond pas. Installe-le (brew install ollama) puis lance-le (brew services start ollama)."
            return false
        }
        #else
        isReady = false
        statusText = "Disponible seulement sur Mac"
        return false
        #endif
    }

    /// Nombre de jetons de contexte à réserver pour ce texte (moins = moins de mémoire).
    static func contextSize(forCharacters count: Int) -> Int {
        // Français : ~3,5 caractères par jeton ; + consigne et réponse.
        let needed = count / 3 + 4_000
        let rounded = ((needed + 4_095) / 4_096) * 4_096
        return min(max(rounded, 8_192), 32_768)
    }

    /// Plus grand texte (en caractères) que l'on envoie d'un bloc.
    static let directLimit = 80_000

    enum LLMError: LocalizedError {
        case http(Int, String)
        case empty
        var errorDescription: String? {
            switch self {
            case .http(let code, let body): return "IA locale : erreur \(code) \(body.prefix(200))"
            case .empty: return "IA locale : réponse vide"
            }
        }
    }

    /// Envoie une consigne et un texte ; renvoie la réponse brute (texte ou JSON).
    /// - schema: schéma JSON imposé à la réponse (sortie structurée d'Ollama), ou nil.
    static func chat(system: String, user: String, schema: [String: Any]? = nil,
                     temperature: Double = 0.3) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "stream": false,
            "keep_alive": "10m",
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "options": [
                "temperature": temperature,
                "num_ctx": contextSize(forCharacters: system.count + user.count),
            ],
        ]
        if let schema { body["format"] = schema }

        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 900   // une longue réunion peut prendre quelques minutes

        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw LLMError.http(code, String(decoding: data, as: UTF8.self)) }
        struct Reply: Decodable { struct Message: Decodable { let content: String }; let message: Message }
        let text = try JSONDecoder().decode(Reply.self, from: data).message.content
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw LLMError.empty }
        return text
    }

    /// Variante qui décode directement la réponse JSON dans un type.
    static func chat<T: Decodable>(_ type: T.Type, system: String, user: String,
                                   schema: [String: Any], temperature: Double = 0.2) async throws -> T {
        let raw = try await chat(system: system, user: user, schema: schema, temperature: temperature)
        // Par sécurité : ne garder que l'objet JSON si le modèle a ajouté du texte autour.
        var json = raw
        if let first = raw.firstIndex(of: "{"), let last = raw.lastIndex(of: "}") {
            json = String(raw[first...last])
        }
        return try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}

/// Petits constructeurs de schéma JSON (format attendu par Ollama).
enum JSONSchema {
    static func object(_ properties: [String: [String: Any]]) -> [String: Any] {
        ["type": "object", "properties": properties, "required": Array(properties.keys)]
    }
    static let string: [String: Any] = ["type": "string"]
    static func array(_ items: [String: Any]) -> [String: Any] { ["type": "array", "items": items] }
}
