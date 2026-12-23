import CarPlay
import UIKit

/// Écran du véhicule. L'appli est déclarée comme appli CarPlay de catégorie « navigation » :
/// c'est la seule catégorie où Apple laisse une appli dessiner librement sur l'écran
/// (dans la fenêtre de base, sous le modèle « carte »). On y affiche le tableau de bord.
///
/// Particularité CarPlay : la fenêtre de base ne reçoit pas le toucher. Les onglets et
/// les vues 3D se pilotent donc avec les boutons CarPlay (barre du haut + boutons ronds).
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var dashboard: DashboardViewController?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        self.carWindow = window

        let dashboard = DashboardViewController(host: .carplay)
        self.dashboard = dashboard
        window.rootViewController = dashboard

        let map = CPMapTemplate()
        map.automaticallyHidesNavigationBar = false   // les onglets restent visibles
        map.leadingNavigationBarButtons = [tabButton("Véhicule", "vehicle"), tabButton("Énergie", "energy")]
        map.trailingNavigationBarButtons = [tabButton("Charge", "charge"), tabButton("Trajet", "trip")]
        map.mapButtons = [
            mapButton("chevron.left") { $0.run("prevView()") },
            mapButton("chevron.right") { $0.run("nextView()") },
            mapButton("circle.lefthalf.filled") { $0.run("cycleTheme()") },
        ]
        interfaceController.setRootTemplate(map, animated: false, completion: nil)
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        window.rootViewController = nil
        dashboard = nil
        carWindow = nil
        self.interfaceController = nil
    }

    // MARK: Boutons

    private func tabButton(_ title: String, _ tab: String) -> CPBarButton {
        CPBarButton(title: title) { [weak self] _ in self?.dashboard?.showTab(tab) }
    }

    private func mapButton(_ symbol: String, action: @escaping (DashboardViewController) -> Void) -> CPMapButton {
        let button = CPMapButton { [weak self] _ in
            if let dashboard = self?.dashboard { action(dashboard) }
        }
        button.image = UIImage(systemName: symbol)
        return button
    }
}
