import Foundation

/// Prochaine réunion affichée par le widget « Prochaine réunion » (avec son ordre du jour).
/// L'appli la publie dans les réglages partagés (App Group) ; le widget la lit.
/// Ce fichier est compilé dans l'appli ET dans l'extension de widgets.
struct WidgetMeeting: Codable, Hashable, Sendable {
    var title: String
    var start: Date
    var agenda: [String]
    /// Identifiant de la réunion préparée, s'il y en a une (pour démarrer avec son ordre du jour).
    var preparedID: String?

    /// Lien qui démarre l'enregistrement (avec l'ordre du jour si la réunion est préparée).
    var recordURL: URL {
        var url = "resumo://record"
        if let preparedID { url += "?prepared=\(preparedID)" }
        return URL(string: url) ?? URL(string: "resumo://record")!
    }
}

enum NextMeetingStore {
    static let kind = "resumo.widget.next"
    private static let key = "resumo.widgetNextMeeting"

    private static var defaults: UserDefaults {
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""
        guard !group.isEmpty, let shared = UserDefaults(suiteName: group) else { return .standard }
        return shared
    }

    static func load() -> [WidgetMeeting] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([WidgetMeeting].self, from: data)) ?? []
    }

    static func save(_ meetings: [WidgetMeeting]) {
        defaults.set(try? JSONEncoder().encode(meetings), forKey: key)
    }
}
