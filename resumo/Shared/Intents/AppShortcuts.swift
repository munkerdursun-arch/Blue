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
        AppShortcut(
            intent: MarkMomentIntent(),
            phrases: ["Marquer ce moment dans \(.applicationName)", "Repère \(.applicationName)"],
            shortTitle: "Marquer",
            systemImageName: "flag.fill"
        )
        AppShortcut(
            intent: StopMeetingIntent(),
            phrases: ["Arrêter \(.applicationName)", "Fin de réunion \(.applicationName)"],
            shortTitle: "Arrêter",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: SummarizePeriodIntent(),
            phrases: ["Résume ma semaine avec \(.applicationName)", "Bilan \(.applicationName)"],
            shortTitle: "Résumer une période",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: MorningBriefingIntent(),
            phrases: ["Mon briefing \(.applicationName)", "Briefing du matin avec \(.applicationName)", "Ma journée avec \(.applicationName)"],
            shortTitle: "Briefing du jour",
            systemImageName: "sun.horizon.fill"
        )
        AppShortcut(
            intent: NextMeetingBriefIntent(),
            phrases: ["Prépare ma prochaine réunion avec \(.applicationName)", "Prochaine réunion \(.applicationName)"],
            shortTitle: "Prochaine réunion",
            systemImageName: "person.2.badge.gearshape"
        )
        AppShortcut(
            intent: SearchNotesIntent(),
            phrases: ["Chercher dans \(.applicationName)"],
            shortTitle: "Chercher",
            systemImageName: "magnifyingglass"
        )
    }
}
