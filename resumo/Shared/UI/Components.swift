import SwiftUI

/// Ligne de la liste des réunions.
struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(meeting.title.isEmpty ? "Réunion" : meeting.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                statusIcon
            }
            HStack(spacing: 6) {
                Text(meeting.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                Text("·")
                Text(TimeFormat.duration(meeting.duration))
                Text(meeting.language.flag)
                Image(systemName: meeting.sourceDevice == "Mac" ? "laptopcomputer" : "iphone")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !meeting.summary.isEmpty {
                Text(meeting.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var statusIcon: some View {
        switch meeting.status {
        case .processing: ProgressView().controlSize(.small)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .ready: EmptyView()
        }
    }
}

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

/// Bouton rond d'enregistrement.
struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color.red.gradient).frame(width: 72, height: 72)
                if isRecording {
                    RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 26, height: 26)
                } else {
                    Image(systemName: "mic.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .shadow(color: .red.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Arrêter l'enregistrement" : "Enregistrer une réunion")
    }
}
