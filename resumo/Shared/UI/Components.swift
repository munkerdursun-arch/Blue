import SwiftUI

/// Filtre de recherche (titre, participants, résumé, transcription).
enum MeetingSearch {
    static func filter(_ meetings: [Meeting], query: String) -> [Meeting] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return meetings }
        return meetings.filter {
            $0.title.localizedStandardContains(q)
                || $0.attendees.localizedStandardContains(q)
                || $0.participantsJSON.localizedStandardContains(q)
                || $0.project.localizedStandardContains(q)
                || (!$0.isLocked && ($0.summary.localizedStandardContains(q) || $0.transcriptText.localizedStandardContains(q)))
                || $0.tagsJSON.localizedStandardContains(q)
        }
    }

    /// Mots-clés d'abord, puis les notes proches par le sens (recherche sémantique).
    @MainActor
    static func smart(_ meetings: [Meeting], query: String, filters: SearchFilters) -> (exact: [Meeting], related: [Meeting]) {
        let pool = filters.apply(meetings)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return (pool, []) }
        let exact = filter(pool, query: q)
        guard q.count >= 4 else { return (exact, []) }
        let ids = Set(exact.map(\.id))
        let related = SemanticSearch.rank(pool.filter { !ids.contains($0.id) }.prefix(200).map { $0 }, query: q, limit: 10)
            .map(\.note)
        return (exact, related)
    }
}

/// Filtres de recherche : personne, période, dossier, projet, catégorie.
struct SearchFilters: Equatable {
    enum Period: String, CaseIterable, Identifiable {
        case any, week, month, quarter, year
        var id: String { rawValue }
        var label: String {
            switch self {
            case .any: "Toutes dates"
            case .week: "7 derniers jours"
            case .month: "30 derniers jours"
            case .quarter: "3 derniers mois"
            case .year: "Cette année"
            }
        }
        var start: Date? {
            let cal = Calendar.current
            switch self {
            case .any: return nil
            case .week: return cal.date(byAdding: .day, value: -7, to: Date())
            case .month: return cal.date(byAdding: .day, value: -30, to: Date())
            case .quarter: return cal.date(byAdding: .month, value: -3, to: Date())
            case .year: return cal.date(from: cal.dateComponents([.year], from: Date()))
            }
        }
    }

    var person = ""
    var period: Period = .any
    var folderID = ""
    var project = ""
    var onlyOpenTasks = false

    var isActive: Bool { !person.isEmpty || period != .any || !folderID.isEmpty || !project.isEmpty || onlyOpenTasks }

    func apply(_ notes: [Meeting]) -> [Meeting] {
        notes.filter { n in
            (person.isEmpty || n.attendeeNames.contains(person) || n.speakers.contains(person))
                && (period.start.map { n.createdAt >= $0 } ?? true)
                && (folderID.isEmpty || n.folderID == folderID)
                && (project.isEmpty || n.project == project)
                && (!onlyOpenTasks || n.openTaskCount > 0)
        }
    }
}

/// Bandeau d'information ou d'erreur.
struct Banner: View {
    let text: String
    var systemImage = "info.circle"
    var tint: Color = .orange

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Bouton rond d'enregistrement (dictée).
struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.record.gradient).frame(width: 72, height: 72)
                if isRecording {
                    RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 26, height: 26)
                } else {
                    Image(systemName: "mic.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .shadow(color: Theme.record.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Arrêter" : "Enregistrer")
    }
}
