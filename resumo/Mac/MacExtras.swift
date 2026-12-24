import AppKit
import Foundation
import Network

// MARK: - Version web intégrée (#29)

/// Sert le site Résumo (lecture des notes iCloud dans un navigateur) depuis l'app Mac,
/// uniquement sur 127.0.0.1 : inaccessible depuis le réseau et Internet. Plus besoin du Terminal.
@MainActor
final class LocalWebServer {
    static let shared = LocalWebServer()
    static let port: UInt16 = 8765
    static var url: URL { URL(string: "http://127.0.0.1:\(port)/")! }

    private var listener: NWListener?
    /// Seuls ces fichiers sont servis (pas les scripts de déploiement).
    private static let allowed: [String: String] = [
        "index.html": "text/html; charset=utf-8", "app.js": "text/javascript; charset=utf-8",
        "styles.css": "text/css; charset=utf-8", "config.js": "text/javascript; charset=utf-8",
        "icon.svg": "image/svg+xml", "manifest.webmanifest": "application/manifest+json",
    ]

    private var webRoot: URL? { Bundle.main.url(forResource: "web", withExtension: nil) }

    var hasConfig: Bool { webRoot.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("config.js").path) } ?? false }

    func open() {
        do {
            try start()
            NSWorkspace.shared.open(Self.url)
        } catch {
            NotificationService.shared.notify(title: "Version web indisponible", body: error.localizedDescription)
        }
    }

    func start() throws {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.handle(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            Task { @MainActor in
                guard let self else { return }
                let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                var name = String(path.split(separator: "?").first ?? "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if name.isEmpty { name = "index.html" }
                let response: Data
                if let type = Self.allowed[name], let root = self.webRoot,
                   let body = try? Data(contentsOf: root.appendingPathComponent(name)) {
                    response = Self.http(200, type: type, body: body)
                } else {
                    response = Self.http(404, type: "text/plain; charset=utf-8", body: Data("Introuvable".utf8))
                }
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private static func http(_ code: Int, type: String, body: Data) -> Data {
        let status = code == 200 ? "OK" : "Not Found"
        let head = "HTTP/1.1 \(code) \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n" +
            "Cache-Control: no-store\r\nX-Robots-Tag: noindex\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}

// MARK: - Export automatique en Markdown (bonus)

/// Chaque note terminée est aussi écrite en Markdown dans un dossier choisi
/// (coffre Obsidian, dossier iCloud Drive…). Les notes verrouillées ne sont pas exportées.
@MainActor
enum AutoExport {
    static func write(_ meeting: Meeting) {
        let folder = AppSettings.autoExportFolder
        guard !folder.isEmpty, !meeting.isLocked else { return }
        let dir = URL(fileURLWithPath: folder)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        var text = Exporter.markdown(Redactor.forSharing(meeting.snapshot))
        if !meeting.decisions.isEmpty {
            text += "\n\n## Décisions\n" + meeting.decisions.map { "- \($0)" }.joined(separator: "\n")
        }
        let date = meeting.createdAt.formatted(.iso8601.year().month().day())
        let url = dir.appendingPathComponent("\(date) \(Exporter.safeFileName(meeting.title)).md")
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Exporter ici"
        panel.message = "Chaque nouvelle note y sera écrite en Markdown (compatible Obsidian, Notion, iA Writer…)."
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: SettingsKey.autoExportFolder)
        }
    }
}
