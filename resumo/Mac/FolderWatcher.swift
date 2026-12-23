import AppKit
import Foundation
import SwiftData

/// Import automatique (#5) : surveille un dossier choisi (enregistrements Zoom, Teams…) et,
/// si l'option est active, les Mémos vocaux synchronisés sur ce Mac. Chaque nouvel audio ou vidéo
/// devient une note (transcription + résumé), une seule fois.
/// Au premier passage, les fichiers déjà présents sont ignorés (pas d'import de tout l'historique).
@MainActor
final class FolderWatcher {
    static let shared = FolderWatcher()

    private static let seenKey = "folderWatcherSeen"
    private static let extensions: Set<String> = ["m4a", "mp3", "wav", "aac", "caf", "mp4", "mov", "m4v", "qta"]
    /// Dossier des Mémos vocaux sur macOS (synchronisés depuis l'iPhone par iCloud).
    /// Emplacement constaté sur les versions récentes de macOS ; il peut changer (non documenté par Apple).
    static let voiceMemosFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings")

    private var task: Task<Void, Never>?
    private var sizes: [String: Int] = [:]

    func start(context: ModelContext) {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.scan(context: context)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var folders: [URL] {
        var out: [URL] = []
        let custom = UserDefaults.standard.string(forKey: SettingsKey.watchFolder) ?? ""
        if !custom.isEmpty { out.append(URL(fileURLWithPath: custom)) }
        if UserDefaults.standard.bool(forKey: SettingsKey.watchVoiceMemos) { out.append(Self.voiceMemosFolder) }
        return out
    }

    private func scan(context: ModelContext) async {
        guard !RecordingController.shared.isBusy else { return }
        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        for folder in folders {
            let initialized = seen.contains("dir:" + folder.path)
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { continue }
            for file in files where Self.extensions.contains(file.pathExtension.lowercased()) {
                let key = file.path
                guard !seen.contains(key) else { continue }
                if !initialized { seen.insert(key); continue }
                // Fichier encore en cours d'écriture (taille qui change) : on attend le prochain passage.
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if sizes[key] != size || size == 0 { sizes[key] = size; continue }
                seen.insert(key)
                UserDefaults.standard.set(Array(seen), forKey: Self.seenKey)
                await MeetingProcessor.importFile(file, language: AppSettings.meetingLanguage, context: context)
            }
            seen.insert("dir:" + folder.path)
        }
        UserDefaults.standard.set(Array(seen), forKey: Self.seenKey)
    }

    static func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Surveiller ce dossier"
        panel.message = "Les nouveaux enregistrements audio ou vidéo de ce dossier seront importés dans Résumo."
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: SettingsKey.watchFolder)
        }
    }

    static func clearFolder() {
        UserDefaults.standard.set("", forKey: SettingsKey.watchFolder)
    }
}
