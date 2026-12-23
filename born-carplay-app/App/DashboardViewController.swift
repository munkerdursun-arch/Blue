import UIKit
import WebKit

/// Affiche le tableau de bord Born (voiture 3D, onglets Véhicule / Énergie / Charge / Trajet,
/// jauges, météo) dans une vue web. Utilisé à la fois sur l'iPhone et sur l'écran CarPlay.
final class DashboardViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    enum Host: String { case phone = "ios", carplay = "carplay" }

    private let host: Host
    private var webView: WKWebView!
    private var pageReady = false
    private var pendingScripts: [String] = []

    init(host: Host) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func loadView() {
        let config = WKWebViewConfiguration()
        // Même stockage pour les deux écrans : les réglages faits sur l'iPhone
        // (capacité batterie, liens d'applis, thème…) s'appliquent aussi dans la voiture.
        config.websiteDataStore = .default()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.04, green: 0.043, blue: 0.05, alpha: 1)
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true } // Safari › Développement
        #endif
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let url = URL(string: "\(BundleSchemeHandler.scheme)://app/index.html?host=\(host.rawValue)")!
        webView.load(URLRequest(url: url))
    }

    /// Exécute une commande de l'API `window.bornDash` (mise en file si la page charge encore).
    func run(_ script: String) {
        let guarded = "window.bornDash && window.bornDash.\(script);"
        guard pageReady else { pendingScripts.append(guarded); return }
        webView.evaluateJavaScript(guarded, completionHandler: nil)
    }

    func showTab(_ tab: String) { run("showTab('\(tab)')") }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageReady = true
        pendingScripts.forEach { webView.evaluateJavaScript($0, completionHandler: nil) }
        pendingScripts.removeAll()
    }

    /// Liens externes (Waze, Spotify, applis de recharge, tel:…) : ouverts par iOS, pas dans la vue.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.scheme == BundleSchemeHandler.scheme || url.scheme == "about" { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    /// window.open(…) (liens https des raccourcis) : ouverts dans Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { UIApplication.shared.open(url) }
        return nil
    }

    /// Si le processus web est arrêté par iOS (mémoire), on recharge simplement la page.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageReady = false
        webView.reload()
    }
}
