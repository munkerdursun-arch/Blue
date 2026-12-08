import AppIntents

/// Phrases Siri et raccourcis proposés automatiquement (aussi pour le bouton Action).
struct ResumoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartMeetingIntent(),
            phrases: [
                "Enregistrer une réunion avec \(.applicationName)",
                "Démarrer \(.applicationName)",
                "Nouvelle réunion \(.applicationName)",
            ],
            shortTitle: "Réunion",
            systemImageName: "waveform.circle.fill"
        )
        AppShortcut(
            intent: DictateIntent(),
            phrases: [
                "Dicter avec \(.applicationName)",
                "Dictée \(.applicationName)",
            ],
            shortTitle: "Dicter",
            systemImageName: "mic.fill"
        )
    }
}
