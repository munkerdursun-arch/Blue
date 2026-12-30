import SwiftData
import SwiftUI

/// Sélection des notes pertinentes pour une question (sur l'appareil, sans index externe).
enum AssistantEngine {
    static let contextBudget = 5_000

    /// Mots significatifs d'une question (accents et casse ignorés, mots courts exclus).
    static func keywords(_ text: String) -> [String] {
        let stop: Set<String> = ["avec", "dans", "pour", "quoi", "quel", "quelle", "quels", "quelles", "est", "les", "des",
                                 "une", "que", "qui", "the", "and", "what", "when", "who", "ile", "bir", "için", "nedir",
                                 "mes", "mon", "mais", "sur", "ont", "été", "fait", "dit"]
        return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !stop.contains($0) }
    }

    /// Score de pertinence : titre et tags comptent plus que la transcription ; bonus aux notes récentes.
    static func score(_ note: Meeting, words: [String]) -> Double {
        func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        let title = fold(note.title), tags = fold(note.tags.joined(separator: " "))
        let summary = fold(note.summary + " " + note.keyPoints.joined(separator: " "))
        let body = fold(note.transcriptText)
        var score = 0.0
        for w in words {
            if title.contains(w) { score += 5 }
            if tags.contains(w) { score += 4 }
            if summary.contains(w) { score += 3 }
            if body.contains(w) { score += 1 }
        }
        let ageDays = Date().timeIntervalSince(note.createdAt) / 86_400
        return score + max(0, 1 - ageDays / 60)
    }

    /// Les 5 notes les plus pertinentes et le texte de contexte (≈ 5 000 caractères).
    static func context(for question: String, in allNotes: [Meeting]) -> (notes: [Meeting], text: String) {
        // « ce mois-ci », « la semaine dernière »… : seulement les notes de la période (#8).
        var notes = allNotes
        if let period = PeriodQuery.interval(in: question) {
            let inPeriod = notes.filter { period.contains($0.createdAt) }
            if !inPeriod.isEmpty { notes = inPeriod }
        }
        // « Qu'a dit Mélissa… » : seulement les notes où cette personne parle, et ses propos.
        let people = Set(notes.flatMap { $0.speakers + $0.attendeeNames })
            .filter { !$0.hasPrefix("Intervenant") && $0 != "Moi" }
            .sorted { $0.count > $1.count }
        let person = people.first { name in
            name.count >= 3 && question.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        if let person {
            let withPerson = notes.filter { $0.speakers.contains(person) || $0.attendeeNames.contains(person) }
            if !withPerson.isEmpty { notes = withPerson }
        }
        let words = keywords(question)
        let ranked: [Meeting]
        if words.isEmpty {
            ranked = Array(notes.prefix(5))
        } else {
            let byWords = notes.map { ($0, score($0, words: words)) }
                .filter { $0.1 >= 1 }
                .sorted { $0.1 > $1.1 }
                .prefix(5).map(\.0)
            // Complète par le sens (« tarif » ↔ « prix ») si les mots-clés trouvent peu de notes.
            var merged = Array(byWords)
            if merged.count < 5 {
                let pool = notes.prefix(150).filter { n in !merged.contains { $0.id == n.id } }
                for hit in SemanticSearch.rank(Array(pool), query: question, limit: 5 - merged.count) {
                    merged.append(hit.note)
                }
            }
            ranked = merged
        }
        let perNote = contextBudget / max(ranked.count, 1)
        let text = ranked.map { note -> String in
            var block = "« \(note.title) » (\(note.createdAt.formatted(date: .abbreviated, time: .shortened)))\n"
            if !note.summary.isEmpty { block += "Résumé : \(note.summary)\n" }
            let tasks = note.actionItems.filter { !$0.done }.map(\.task)
            if !tasks.isEmpty { block += "Tâches : \(tasks.joined(separator: " ; "))\n" }
            if let person {
                let said = note.segments.filter { $0.speaker == person }.map(\.text).joined(separator: " ")
                if !said.isEmpty { block += "Propos de \(person) : \(excerpt(of: said, words: words, length: perNote / 2))\n" }
            }
            let remaining = perNote - block.count
            if remaining > 200 { block += "Extrait : \(excerpt(of: note.transcriptText, words: words, length: remaining))" }
            return String(block.prefix(perNote))
        }.joined(separator: "\n---\n")
        return (ranked, text)
    }

    /// Passage de la transcription centré sur le premier mot-clé trouvé.
    static func excerpt(of text: String, words: [String], length: Int) -> String {
        guard text.count > length else { return text }
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        if let w = words.first(where: { folded.contains($0) }), let r = folded.range(of: w) {
            let offset = folded.distance(from: folded.startIndex, to: r.lowerBound)
            let start = max(0, min(offset - length / 3, text.count - length))
            let s = text.index(text.startIndex, offsetBy: start)
            return String(text[s...].prefix(length))
        }
        return String(text.prefix(length))
    }
}

/// Assistant : pose des questions sur toutes tes notes (ou une seule).
struct AssistantView: View {
    var scope: Meeting? = nil
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var allNotes: [Meeting]
    @Environment(\.dismiss) private var dismiss

    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        var answer: String = ""
        var sources: [Meeting] = []
        var failed = false
    }

    @State private var exchanges: [Exchange] = []
    @State private var input = ""
    @State private var thinking = false
    @State private var voice = VoiceQuestion()
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        scope == nil
            ? ["Quelles sont mes tâches de la semaine ?", "Résume mes réunions récentes", "Qu'a-t-on décidé sur le budget ?", "Quelles idées ai-je notées ?"]
            : ["Quelles décisions ont été prises ?", "Qui doit faire quoi ?", "Quels sont les points en suspens ?", "Résume en 3 phrases"]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if exchanges.isEmpty { intro }
                        ForEach(exchanges) { exchange in bubble(exchange).id(exchange.id) }
                        if thinking {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Je cherche dans tes notes…").foregroundStyle(.secondary) }
                                .id("thinking")
                        }
                    }
                    .padding()
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: exchanges.count) {
                    guard let last = exchanges.last?.id else { return }
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            inputBar
        }
        .themedBackground()
        .navigationTitle(scope == nil ? "Assistant" : "Demander à la note")
        .toolbar {
            if scope != nil { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            if !exchanges.isEmpty {
                ToolbarItem { Button { exchanges = [] } label: { Label("Nouvelle conversation", systemImage: "square.and.pencil") } }
            }
        }
        .navigationDestination(for: Meeting.self) { NoteDetailView(meeting: $0) }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            IconBadge(symbol: "sparkles", size: 48)
            Text(scope == nil ? "Demande n'importe quoi sur tes notes" : "Pose une question sur « \(scope!.title) »")
                .font(.title3.weight(.bold))
            Text("Les réponses sont générées sur l'appareil par Apple Intelligence, à partir de tes enregistrements uniquement.")
                .font(.callout).foregroundStyle(.secondary)
            if let reason = Summarizer.unavailableReason { Banner(text: reason, systemImage: "exclamationmark.triangle") }
            FlowLayout(spacing: 8) {
                ForEach(suggestions, id: \.self) { s in
                    Button { ask(s) } label: { Chip(text: s, symbol: "sparkle") }.buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 20)
    }

    private func bubble(_ exchange: Exchange) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer(minLength: 40)
                Text(exchange.question)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if !exchange.answer.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(LocalizedStringKey(exchange.answer)).textSelection(.enabled)
                        .foregroundStyle(exchange.failed ? .orange : .primary)
                    if !exchange.sources.isEmpty {
                        Text("Sources").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(exchange.sources) { note in
                                if scope == nil {
                                    NavigationLink(value: note) { Chip(text: note.title, symbol: note.category.symbol, color: Theme.color(note.category.colorName)) }
                                        .buttonStyle(.plain)
                                } else {
                                    Chip(text: note.title, symbol: note.category.symbol, color: Theme.color(note.category.colorName))
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Pose ta question…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { ask(input) }
                .onChange(of: voice.text) { _, heard in if voice.isListening { input = heard } }
            Button {
                if voice.isListening {
                    let question = voice.stop()
                    if !question.trimmingCharacters(in: .whitespaces).isEmpty { ask(question) }
                } else {
                    Task { await voice.start() }
                }
            } label: {
                Image(systemName: voice.isListening ? "waveform.circle.fill" : "mic.circle")
                    .font(.system(size: 28))
                    .foregroundStyle(voice.isListening ? Color.red : Color.secondary)
                    .symbolEffect(.pulse, isActive: voice.isListening)
            }
            .buttonStyle(.plain)
            .disabled(thinking)
            .accessibilityLabel(voice.isListening ? "Arrêter et envoyer la question" : "Poser la question à voix haute")
            .help(voice.problem ?? "Poser la question à voix haute")
            Button { ask(input) } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                    .foregroundStyle(input.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : Theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || thinking)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.cardBorder))
        .padding(.horizontal).padding(.vertical, 8)
        #if os(iOS)
        .padding(.bottom, scope == nil ? 70 : 0)   // au-dessus de la barre « Enregistrer » sur iPhone
        #endif
    }

    private func ask(_ raw: String) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !thinking else { return }
        input = ""
        focused = false
        let history = exchanges.filter { !$0.failed }.map { (question: $0.question, answer: $0.answer) }
        exchanges.append(Exchange(question: question))
        let index = exchanges.count - 1
        let pool = scope.map { [$0] } ?? allNotes
        let (sources, context) = AssistantEngine.context(for: question, in: pool)
        thinking = true
        Task {
            defer { thinking = false }
            guard !sources.isEmpty else {
                exchanges[index].answer = "Je n'ai trouvé aucune note qui parle de ça. Essaie d'autres mots."
                exchanges[index].failed = true
                return
            }
            do {
                exchanges[index].answer = try await Summarizer.answer(question: question, context: context,
                                                                      history: history, language: AppSettings.summaryLanguage)
                exchanges[index].sources = sources
            } catch {
                exchanges[index].answer = error.localizedDescription
                exchanges[index].failed = true
            }
        }
    }
}
