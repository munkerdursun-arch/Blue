import UIKit

/// Point d'entrée. Les deux écrans (iPhone et CarPlay) sont déclarés dans Info.plist
/// (UIApplicationSceneManifest) ; iOS crée la bonne scène selon l'écran connecté.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        true
    }
}
