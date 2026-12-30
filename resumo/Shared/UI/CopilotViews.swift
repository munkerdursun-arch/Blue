import SwiftData
import SwiftUI

// MARK: - #1 Souffleur pendant l'enregistrement

struct CopilotCard: View {
    var copilot = LiveCopilot.shared

    var body: some View {
        if let hint = copilot.latest {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: hint.kind == .answer ? "lightbulb.fill" : "person.fill.questionmark")
                    .font(.title3).foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hint.title).font(.caption.weight(.bold)).opacity(0.8)
                    Text(hint.detail).font(.callout).lineLimit(4)
                    if !hint.source.isEmpty { Text(hint.source).font(.caption2).opacity(0.7) }
                }
                Spacer(minLength: 0)
                Button { withAnimation { copilot.dismiss(hint) } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Masquer le conseil")
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - #2 Tâches que cette réunion semble avoir terminées

struct CompletionSuggestions: View {
    let meeting: Meeting
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @AppStorage("dismissedCompletions") private var dismissed = ""
    @State private var found: [CommitmentLoop.Completion] = []

    var body: some View {
        let visible = found.filter { !dismissed.contains($0.id.uuidString) }
        Group {
            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Tâches peut-être terminées", systemImage: "checkmark.circle.badge.questionmark")
                        .font(.headline).foregroundStyle(.green)
                    ForEach(visible) { completion in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(completion.task.task).font(.callout.weight(.semibold))
                            Text("« \(completion.evidence.prefix(140)) » · tâche de « \(completion.note.title) »\(completion.task.owner.isEmpty ? "" : " (\(completion.task.owner))")")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Cocher comme faite") {
                                    CommitmentLoop.markDone(completion, context: context)
                                    dismissed += completion.id.uuidString + ","
                                }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                                Button("Non") { dismissed += completion.id.uuidString + "," }
                                    .buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .task(id: meeting.segments.count) {
            found = CommitmentLoop.completions(in: meeting, notes: Array(notes.prefix(400)))
        }
    }
}

// MARK: - #2 Relance d'une tâche arrivée à échéance

struct NudgeButtons: View {
    let item: ActionItem
    let note: Meeting

    var body: some View {
        let text = CommitmentLoop.nudgeText(item, note: note)
        HStack(spacing: 10) {
            ShareLink(item: text) {
                Label("Relancer \(item.owner.components(separatedBy: " ").first ?? item.owner)", systemImage: "paperplane")
            }
            if let email = CommitmentLoop.email(for: item.owner),
               let url = URL(string: "mailto:\(email)?subject=\(enc("Point sur : \(item.task)"))&body=\(enc(text))") {
                Link(destination: url) { Label("Par e-mail", systemImage: "envelope") }
            }
            Spacer()
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.borderless)
        .padding(.leading, 34).padding(.bottom, 6)
    }

    private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "" }
}

// MARK: - #3 Écouter le briefing du jour

struct BriefingButton: View {
    var reader = SpeechReader.shared

    var body: some View {
        Button { reader.toggle(MorningBriefing.text(), id: "briefing") } label: {
            Label(reader.speakingID == "briefing" ? "Arrêter" : "Mon briefing",
                  systemImage: reader.speakingID == "briefing" ? "stop.circle.fill" : "play.circle.fill")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderless)
        .help("Écouter le briefing du jour : réunions, ordres du jour, tâches et relances")
    }
}
