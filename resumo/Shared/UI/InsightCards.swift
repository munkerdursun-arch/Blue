import AVFoundation
import SwiftData
import SwiftUI

// Cartes ajoutées sous le résumé d'une note (lot 5).

// MARK: - Analyse de la réunion (#10) + coach (#11)

struct AnalysisCard: View {
    let meeting: Meeting
    let onPlay: (Double) -> Void
    @State private var expanded = false

    private var me: String {
        let name = AppSettings.myName
        return !name.isEmpty && meeting.speakers.contains(name) ? name : "Moi"
    }

    var body: some View {
        let analysis = MeetingAnalysis(segments: meeting.segments, me: me)
        if analysis.shares.count > 1 || analysis.coach != nil {
            VStack(alignment: .leading, spacing: 10) {
                Button { withAnimation { expanded.toggle() } } label: {
                    HStack {
                        Label("Analyse de la réunion", systemImage: "chart.pie.fill").font(.headline).foregroundStyle(.cyan)
                        Spacer()
                        if !analysis.unanswered.isEmpty {
                            Text("\(analysis.unanswered.count) question\(analysis.unanswered.count > 1 ? "s" : "") sans réponse")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Masquer l'analyse" : "Afficher l'analyse")

                if analysis.shares.count > 1 {
                    ForEach(analysis.shares.prefix(expanded ? 12 : 4)) { share in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(share.speaker).font(.callout.weight(.medium))
                                Spacer()
                                Text("\(Int((share.ratio * 100).rounded())) % · \(TimeFormat.clock(share.seconds)) · \(share.turns) prises")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                Capsule().fill(.cyan.opacity(0.15))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(.cyan).frame(width: max(4, geo.size.width * share.ratio))
                                    }
                            }
                            .frame(height: 6)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                if expanded {
                    if !analysis.unanswered.isEmpty {
                        Divider()
                        Text("Questions restées sans réponse").font(.subheadline.weight(.semibold))
                        ForEach(analysis.unanswered.prefix(8)) { q in
                            Button { onPlay(q.start) } label: {
                                HStack(alignment: .top) {
                                    Text(TimeFormat.clock(q.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    Text("\(q.speaker) : \(q.text)").font(.callout).multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } else if !analysis.questions.isEmpty {
                        Text("\(analysis.questions.count) questions posées, toutes ont eu une réponse.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let coach = analysis.coach {
                        Divider()
                        Label("Coach de prise de parole (\(coach.speaker))", systemImage: "figure.mind.and.body")
                            .font(.subheadline.weight(.semibold))
                        HStack(spacing: 16) {
                            metric("\(coach.wordsPerMinute)", "mots/min")
                            metric("\(coach.fillers.reduce(0) { $0 + $1.count })", "tics de langage")
                            metric("\(coach.longSentences)", "phrases longues")
                        }
                        ForEach(coach.tips, id: \.self) { tip in
                            Label(tip, systemImage: "lightbulb").font(.callout)
                        }
                        Text("Calculé sur l'appareil, à partir de la transcription (les « euh » ne sont pas toujours transcrits).")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            .card()
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Décisions (#7)

struct DecisionsCard: View {
    let meeting: Meeting
    @State private var working = false

    var body: some View {
        let decisions = meeting.decisions
        if !decisions.isEmpty || (!meeting.summary.isEmpty && Summarizer.unavailableReason == nil) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Décisions", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(.green)
                    Spacer()
                    Button { Task { await extract() } } label: {
                        if working { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .disabled(working)
                    .accessibilityLabel("Relever à nouveau les décisions")
                }
                if decisions.isEmpty {
                    Text(working ? "Recherche des décisions…" : "Aucune décision relevée.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(decisions, id: \.self) { d in
                        Label { Text(d).textSelection(.enabled) } icon: { Image(systemName: "checkmark").foregroundStyle(.green) }
                    }
                }
            }
            .card()
        }
    }

    private func extract() async {
        working = true
        defer { working = false }
        if let list = try? await Extraction.decisions(for: meeting) {
            meeting.decisions = list
            try? ModelStore.shared.mainContext.save()
        }
    }
}

// MARK: - Chapitres (bonus)

struct ChaptersCard: View {
    let meeting: Meeting
    let onPlay: (Double) -> Void

    var body: some View {
        let chapters = meeting.chapters
        if !chapters.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Chapitres", systemImage: "list.number").font(.headline).foregroundStyle(.purple)
                ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                    Button { onPlay(chapter.start) } label: {
                        HStack {
                            Text("\(index + 1).").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                            Text(chapter.title).font(.callout)
                            Spacer()
                            Text(TimeFormat.clock(chapter.start)).font(.caption.monospacedDigit()).foregroundStyle(.purple)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chapitre \(index + 1), \(chapter.title), à \(TimeFormat.clock(chapter.start))")
                }
            }
            .card()
        }
    }
}

// MARK: - Chiffres clés + rendez-vous évoqués (bonus)

struct FiguresAndDatesCard: View {
    let meeting: Meeting
    let onPlay: (Double) -> Void
    @State private var added: Set<String> = []
    @State private var errorText: String?

    var body: some View {
        let figures = KeyFigures.extract(from: meeting.segments).prefix(12)
        let dates = MentionedDates.extract(from: meeting.segments, recordedAt: meeting.createdAt)
        if !figures.isEmpty || !dates.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !figures.isEmpty {
                    Label("Chiffres clés", systemImage: "number.circle.fill").font(.headline).foregroundStyle(.orange)
                    ForEach(Array(figures)) { f in
                        Button { onPlay(max(0, f.time - 2)) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Text(f.text).font(.callout.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.orange.opacity(0.15), in: Capsule())
                                Text(f.context).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !dates.isEmpty {
                    if !figures.isEmpty { Divider() }
                    Label("Rendez-vous évoqués", systemImage: "calendar.badge.plus").font(.headline).foregroundStyle(.blue)
                    ForEach(dates) { m in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.date.formatted(date: .complete, time: .shortened)).font(.callout.weight(.medium))
                                Text("« \(m.sentence) »").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Button {
                                Task { await addToCalendar(m) }
                            } label: {
                                Label(added.contains(m.id) ? "Ajouté" : "Ajouter", systemImage: added.contains(m.id) ? "checkmark" : "plus")
                            }
                            .buttonStyle(SoftButtonStyle())
                            .disabled(added.contains(m.id))
                        }
                    }
                    if let errorText { Text(errorText).font(.caption).foregroundStyle(.red) }
                }
            }
            .card()
        }
    }

    private func addToCalendar(_ m: MentionedDates.Mention) async {
        do {
            try await CalendarService.shared.createEvent(title: "Suite : \(meeting.title)", start: m.date, minutes: 30,
                                                         notes: "« \(m.sentence) »\n\nRésumo : \(meeting.title)")
            added.insert(m.id)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Réunions récurrentes (#20) + ce qui a changé (bonus)

struct SeriesCard: View {
    let meeting: Meeting
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt) private var notes: [Meeting]
    @State private var changes: String?
    @State private var working = false

    var body: some View {
        let related = MeetingSeries.related(to: meeting, in: notes)
        if !related.isEmpty {
            let previous = related.last { $0.createdAt < meeting.createdAt }
            VStack(alignment: .leading, spacing: 8) {
                Label("Série : \(related.count + 1) réunions", systemImage: "repeat").font(.headline).foregroundStyle(.indigo)
                ForEach(related.suffix(5)) { note in
                    NavigationLink(value: note) {
                        HStack {
                            Text(note.createdAt.formatted(date: .abbreviated, time: .omitted)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(note.title).font(.callout).lineLimit(1)
                            Spacer()
                            if note.openTaskCount > 0 {
                                Text("\(note.openTaskCount) à faire").font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                if let previous, !meeting.summary.isEmpty, !previous.summary.isEmpty {
                    if let changes {
                        Divider()
                        Text("Depuis le \(previous.createdAt.formatted(date: .abbreviated, time: .omitted))").font(.subheadline.weight(.semibold))
                        Text(LocalizedStringKey(changes)).textSelection(.enabled)
                    } else {
                        Button {
                            Task {
                                working = true
                                changes = try? await Extraction.changes(from: previous, to: meeting)
                                working = false
                            }
                        } label: {
                            if working { ProgressView().controlSize(.small) } else {
                                Label("Qu'est-ce qui a changé depuis la dernière fois ?", systemImage: "arrow.left.arrow.right")
                            }
                        }
                        .buttonStyle(SoftButtonStyle())
                        .disabled(working || Summarizer.unavailableReason != nil)
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Fiches de révision et quiz (#14)

struct FlashcardsView: View {
    let meeting: Meeting
    @State private var index = 0
    @State private var revealed = false
    @State private var known: Set<UUID> = []
    @State private var working = false
    @State private var errorText: String?

    var body: some View {
        let cards = meeting.flashcards
        VStack(spacing: 18) {
            if cards.isEmpty {
                ContentUnavailableView {
                    Label("Pas encore de fiches", systemImage: "rectangle.on.rectangle.angled")
                } description: {
                    Text("Résumo prépare des questions-réponses à partir de ce cours, sur l'appareil.")
                } actions: {
                    Button { Task { await generate() } } label: {
                        if working { ProgressView() } else { Label("Créer les fiches", systemImage: "sparkles") }
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .disabled(working || Summarizer.unavailableReason != nil)
                }
                if let errorText { Text(errorText).font(.caption).foregroundStyle(.red) }
            } else if index >= cards.count {
                ContentUnavailableView {
                    Label("Terminé !", systemImage: "checkmark.seal.fill")
                } description: {
                    Text("\(known.count) / \(cards.count) fiches sues.")
                } actions: {
                    Button("Revoir celles à retravailler") {
                        index = cards.firstIndex { !known.contains($0.id) } ?? 0
                        revealed = false
                    }
                    .disabled(known.count == cards.count)
                    Button("Tout recommencer") { index = 0; known = []; revealed = false }
                }
            } else {
                let card = cards[index]
                Text("Fiche \(index + 1) / \(cards.count)").font(.caption).foregroundStyle(.secondary)
                Button { withAnimation(.spring) { revealed.toggle() } } label: {
                    VStack(spacing: 14) {
                        Text(card.question).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        if revealed {
                            Divider()
                            Text(card.answer).font(.body).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        } else {
                            Text("Touche pour voir la réponse").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .accessibilityHint(revealed ? "" : "Affiche la réponse")
                if revealed {
                    HStack(spacing: 12) {
                        Button { next(knew: false, card) } label: { Label("À revoir", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.bordered)
                        Button { next(knew: true, card) } label: { Label("Je savais", systemImage: "checkmark") }
                            .buttonStyle(.borderedProminent).tint(.green)
                    }
                }
            }
            Spacer()
        }
        .padding()
        .navigationTitle("Réviser : \(meeting.title)")
    }

    private func next(knew: Bool, _ card: Flashcard) {
        if knew { known.insert(card.id) } else { known.remove(card.id) }
        revealed = false
        index += 1
    }

    private func generate() async {
        working = true
        defer { working = false }
        do {
            meeting.flashcards = try await Extraction.flashcards(for: meeting)
            try? ModelStore.shared.mainContext.save()
            if meeting.flashcards.isEmpty { errorText = "Pas assez de contenu pour créer des fiches." }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Lecture à voix haute (bonus)

@MainActor
@Observable
final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = SpeechReader()
    private let synth = AVSpeechSynthesizer()
    private(set) var isSpeaking = false

    override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(_ text: String, language: String) {
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
            isSpeaking = false
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        synth.speak(utterance)
        isSpeaking = true
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}

// MARK: - Recherche dans une note (bonus)

/// Texte avec les occurrences de `query` surlignées.
enum Highlight {
    static func text(_ s: String, query: String) -> AttributedString {
        var out = AttributedString(s)
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return out }
        var searchRange = out.startIndex..<out.endIndex
        while let r = out[searchRange].range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) {
            out[r].backgroundColor = .yellow.opacity(0.55)
            out[r].foregroundColor = .black
            searchRange = r.upperBound..<out.endIndex
        }
        return out
    }
}
