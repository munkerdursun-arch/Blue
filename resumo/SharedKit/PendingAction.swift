import Foundation

/// Action demandée depuis l'extérieur de l'appli (Siri, Raccourcis, bouton Action,
/// Centre de contrôle, Live Activity, widget). Elle est déposée dans les réglages
/// partagés (App Group) puis consommée par l'appli dès qu'elle est active.
/// Ce fichier est compilé dans l'appli ET dans l'extension de widgets.
enum PendingAction: String {
    case recordMeeting
    case stopMeeting
    case dictate
    /// Ouvrir « Ta semaine » (notification du vendredi).
    case weekReview
    /// « Marquer ce moment » pendant un enregistrement (bouton Action, Centre de contrôle).
    case markMoment
    /// Point suivant de l'ordre du jour (Live Activity).
    case nextAgendaPoint
    /// Lire le briefing du matin (notification de 7 h 45).
    case briefing

    private static let key = "resumo.pendingAction"
    private static let dateKey = "resumo.pendingActionDate"

    private static var defaults: UserDefaults {
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""
        guard !group.isEmpty, let shared = UserDefaults(suiteName: group) else { return .standard }
        return shared
    }

    /// Dépose une action et prévient l'appli si elle tourne déjà.
    static func set(_ action: PendingAction) {
        defaults.set(action.rawValue, forKey: key)
        defaults.set(Date().timeIntervalSince1970, forKey: dateKey)
        NotificationCenter.default.post(name: .resumoPendingAction, object: nil)
    }

    /// Récupère (et efface) l'action en attente. Une action de plus de 2 minutes est
    /// ignorée pour ne pas lancer un enregistrement par surprise.
    static func consume() -> PendingAction? {
        guard let raw = defaults.string(forKey: key) else { return nil }
        let age = Date().timeIntervalSince1970 - defaults.double(forKey: dateKey)
        defaults.removeObject(forKey: key)
        guard age < 120 else { return nil }
        return PendingAction(rawValue: raw)
    }
}

extension Notification.Name {
    static let resumoPendingAction = Notification.Name("ResumoPendingAction")
}
