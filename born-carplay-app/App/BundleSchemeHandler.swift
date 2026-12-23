import Foundation
import WebKit
import UniformTypeIdentifiers

/// Sert les fichiers du tableau de bord embarqué via l'adresse « borndash://app/… ».
///
/// Pourquoi pas file:// ? WebKit refuse de charger des modules JavaScript (import/export,
/// utilisés par le tableau de bord et three.js) depuis file://. Un schéma personnalisé donne
/// une vraie « origine » : modules, localStorage et IndexedDB fonctionnent normalement.
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "borndash"
    /// Dossier copié tel quel dans l'appli (référence de dossier dans project.yml).
    private let root: URL? = Bundle.main.url(forResource: "cupra-born-dash", withExtension: nil)

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let root else {
            return fail(task, code: 500)
        }
        var path = url.path.isEmpty || url.path == "/" ? "/index.html" : url.path
        path = path.removingPercentEncoding ?? path
        let file = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL

        // Sécurité : on ne sert que des fichiers situés dans le dossier du tableau de bord.
        guard file.path.hasPrefix(root.standardizedFileURL.path),
              let data = try? Data(contentsOf: file) else {
            return fail(task, code: 404)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": Self.mimeType(for: file),
            "Content-Length": String(data.count),
            "Cache-Control": "no-cache",
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask, code: Int) {
        task.didFailWithError(NSError(domain: "BornDash", code: code))
    }

    /// Types MIME explicites pour les fichiers importants (les modules JS doivent être servis
    /// en text/javascript, sinon WebKit refuse de les exécuter).
    static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "webmanifest": return "application/json"
        case "svg": return "image/svg+xml"
        case "glb": return "model/gltf-binary"
        case "wasm": return "application/wasm"
        default:
            return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
