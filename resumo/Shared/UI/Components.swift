import SwiftUI

/// Filtre de recherche (titre, participants, résumé, transcription).
enum MeetingSearch {
    static func filter(_ meetings: [Meeting], query: String) -> [Meeting] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return meetings }
        return meetings.filter {
            $0.title.localizedStandardContains(q)
                || $0.attendees.localizedStandardContains(q)
                || $0.summary.localizedStandardContains(q)
                || $0.transcriptText.localizedStandardContains(q)
                || $0.tagsJSON.localizedStandardContains(q)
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
