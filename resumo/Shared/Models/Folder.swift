import Foundation
import SwiftData

/// Dossier de classement, créé par l'utilisateur. Synchronisé par iCloud.
/// Les notes pointent vers un dossier par son identifiant (Meeting.folderID) :
/// pas de relation SwiftData, plus simple et plus robuste avec CloudKit.
@Model
final class Folder {
    var id: UUID = UUID()
    var name: String = ""
    var colorName: String = "indigo"
    var symbol: String = "folder.fill"
    var createdAt: Date = Date()
    var sortIndex: Int = 0

    init(name: String, colorName: String = "indigo", symbol: String = "folder.fill", sortIndex: Int = 0) {
        self.name = name
        self.colorName = colorName
        self.symbol = symbol
        self.sortIndex = sortIndex
    }

    static let colorChoices = ["indigo", "blue", "teal", "green", "yellow", "orange", "red", "pink", "purple", "gray"]
    static let symbolChoices = [
        "folder.fill", "briefcase.fill", "house.fill", "person.2.fill", "graduationcap.fill", "lightbulb.fill",
        "heart.fill", "star.fill", "cart.fill", "airplane", "car.fill", "dumbbell.fill",
        "stethoscope", "banknote.fill", "hammer.fill", "music.note",
    ]
}
