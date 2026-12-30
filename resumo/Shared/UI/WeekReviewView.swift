import SwiftData
import SwiftUI

/// « Ta semaine » : chaque vendredi, sujets, décisions, une idée à reprendre et ce qui t'attend.
/// Le bilan est rédigé par l'IA à partir des notes de la semaine, puis gardé en cache sur l'appareil.
struct WeekReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]
    @State private var text = ""
    @State private var working = false
    @State private var errorText: String?

    private static let cacheKey = "weekReviewCache"

    /// Lundi 0 h de la semaine en cours.
    static var weekStart: Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.locale = Locale(identifier: "fr_FR")
        return calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Calendar.current.startOfDay(for: Date())
    }

    private static var weekKey: String {
        let comps = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        return "\(comps.yearForWeekOfYear ?? 0)-\(comps.weekOfYear ?? 0)"
    }

    private var weekNotes: [Meeting] {
        notes.filter { $0.createdAt >= Self.weekStart && !$0.tags.contains("combiné") }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if let errorText { Banner(text: errorText, systemImage: "exclamationmark.triangle") }
                    if weekNotes.isEmpty {
                        Banner(text: "Aucune note enregistrée cette semaine pour l'instant.", systemImage: "tray")
                    } else if working {
                        HStack(spacing: 10) { ProgressView(); Text("Bilan de \(weekNotes.count) notes…") }
                            .frame(maxWidth: .infinity).card()
                    } else if !text.isEmpty {
                        Text(LocalizedStringKey(text))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    }
                }
                .padding()
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .themedBackground()
            .navigationTitle("Ta semaine")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                if !text.isEmpty {
                    ToolbarItemGroup(placement: .primaryAction) {
                        ListenButton(text: text, id: "week")
                        ShareLink(item: text) { Label("Partager", systemImage: "square.and.arrow.up") }
                        Button { Task { await generate() } } label: { Label("Mettre à jour", systemImage: "arrow.clockwise") }
                            .disabled(working)
                    }
                }
            }
            .task {
                if let cached = (UserDefaults.standard.dictionary(forKey: Self.cacheKey) as? [String: String])?[Self.weekKey] {
                    text = cached
                } else if !weekNotes.isEmpty {
                    await generate()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }

    private var header: some View {
        let tasks = weekNotes.reduce(0) { $0 + $1.openTaskCount }
        return HStack(spacing: 10) {
            stat("\(weekNotes.count)", "notes")
            stat(TimeFormat.duration(weekNotes.reduce(0) { $0 + $1.duration }), "enregistrées")
            stat("\(tasks)", "tâches ouvertes")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 12)
    }

    private func generate() async {
        working = true
        errorText = nil
        defer { working = false }
        var material = CombineNotesView.material(for: weekNotes.reversed())
        let events = CalendarService.shared.upcomingEvents(hours: 24 * 7)
        if !events.isEmpty {
            material += "\n## Agenda des 7 prochains jours\n" + events.prefix(15).map {
                "- \($0.title ?? "Réunion") – \(Summarizer.dateContext($0.startDate))"
            }.joined(separator: "\n")
        }
        do {
            let result = try await Summarizer.compose(instruction: """
                Rédige le bilan de la semaine de l'utilisateur, en le tutoyant, avec exactement ces quatre sections :
                ## Sujets de la semaine
                (les thèmes abordés, une ligne chacun, avec la note d'origine)
                ## Décisions
                (les décisions prises ; écris « Aucune décision notée » s'il n'y en a pas)
                ## Une idée à reprendre
                (une seule idée, intuition ou piste évoquée mais pas encore traitée, et pourquoi y revenir)
                ## Ce qui t'attend
                (tâches non faites avec leur échéance et responsable, puis les réunions à venir de l'agenda)
                Sois concis : 150 à 350 mots au total.
                """, material: material, language: AppSettings.summaryLanguage)
            text = result
            var cache = (UserDefaults.standard.dictionary(forKey: Self.cacheKey) as? [String: String]) ?? [:]
            cache = cache.filter { $0.key >= String(Self.weekKey.prefix(4)) }   // garde l'année en cours
            cache[Self.weekKey] = result
            UserDefaults.standard.set(cache, forKey: Self.cacheKey)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
