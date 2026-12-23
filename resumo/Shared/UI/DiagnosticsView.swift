import SwiftData
import SwiftUI

/// Diagnostic : état des moteurs, durées de traitement, erreurs récentes et vérifications automatiques.
/// Utile pour repérer vite un problème (IA locale arrêtée, langue non installée, note bloquée…).
struct DiagnosticsView: View {
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @State private var speech: [MeetingLanguage: Bool] = [:]
    @State private var localReady: Bool?
    @State private var checks: [SelfTest.Result] = []
    @State private var running = false

    var body: some View {
        Form {
            Section("Moteurs") {
                ForEach(MeetingLanguage.allCases.filter { $0 != .auto }) { lang in
                    row("Transcription Apple \(lang.flag) \(lang.label)", ok: speech[lang],
                        detail: speech[lang] == false ? "Whisper sera utilisé" : nil)
                }
                #if os(macOS)
                row("IA locale (Ollama)", ok: localReady, detail: LocalLLM.statusText)
                #endif
                row("IA Apple (résumés)", ok: Summarizer.unavailableReason == nil, detail: Summarizer.unavailableReason)
            }
            Section("Traitements") {
                let processed = notes.filter { $0.processingSeconds > 0 }
                let avg = processed.isEmpty ? 0 : processed.map(\.processingSeconds).reduce(0, +) / Double(processed.count)
                LabeledContent("Notes", value: "\(notes.count)")
                LabeledContent("En cours", value: "\(notes.filter { $0.status == .processing }.count)")
                LabeledContent("En erreur", value: "\(notes.filter { $0.status == .failed }.count)")
                LabeledContent("Durée moyenne de traitement", value: processed.isEmpty ? "—" : TimeFormat.duration(avg))
                if let worst = processed.max(by: { $0.processingSeconds / max($0.duration, 1) < $1.processingSeconds / max($1.duration, 1) }) {
                    LabeledContent("Plus lent (par minute d'audio)", value: "\(worst.title.isEmpty ? "Sans titre" : worst.title) · \(TimeFormat.duration(worst.processingSeconds))")
                }
            }
            let failed = notes.filter { $0.status == .failed }.prefix(5)
            if !failed.isEmpty {
                Section("Dernières erreurs") {
                    ForEach(Array(failed)) { note in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title.isEmpty ? "Sans titre" : note.title).font(.callout.weight(.semibold))
                            Text(note.errorMessage.isEmpty ? "Erreur inconnue" : note.errorMessage).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                Button(running ? "Vérification…" : "Lancer les vérifications automatiques") {
                    running = true
                    Task { checks = await SelfTest.runAll(); running = false }
                }
                .disabled(running)
                ForEach(checks) { check in
                    row(check.name, ok: check.passed, detail: check.detail)
                }
            } header: {
                Text("Tests")
            } footer: {
                Text("Vérifie les briques internes (reconnaissance des voix, découpe de la transcription, données, IA) sans rien modifier.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Diagnostic")
        .task {
            for lang in MeetingLanguage.allCases where lang != .auto {
                if let locale = lang.appleLocale { speech[lang] = await SpeechSupport.appleSupports(locale) }
            }
            #if os(macOS)
            localReady = await LocalLLM.refresh()
            #endif
        }
    }

    private func row(_ title: String, ok: Bool?, detail: String?) -> some View {
        HStack(alignment: .top) {
            Image(systemName: ok == nil ? "circle.dotted" : ok! ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok == nil ? Color.secondary : ok! ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail, !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Vérifications automatiques intégrées (tests sans dépendance, exécutables sur l'appareil).
@MainActor
enum SelfTest {
    struct Result: Identifiable {
        let id = UUID()
        let name: String
        let passed: Bool
        var detail: String? = nil
    }

    static func runAll() async -> [Result] {
        var out: [Result] = []
        func check(_ name: String, _ ok: Bool, _ detail: String? = nil) { out.append(Result(name: name, passed: ok, detail: ok ? nil : detail)) }

        // Empreintes vocales : une voix est identique à elle-même, différente de son opposée.
        let a: [Float] = [0.2, 0.5, -0.1, 0.9], b = a.map { -$0 }
        check("Comparaison des voix", abs(VoiceprintStore.cosine(a, a) - 1) < 0.001 && VoiceprintStore.cosine(a, b) < 0,
              "La similarité cosinus est incorrecte.")

        // Recollage des morceaux de transcription.
        let parts = [TranscriptSegment(start: 0, end: 1, text: "Bonjour", speaker: "Moi"),
                     TranscriptSegment(start: 1.2, end: 2, text: "à tous", speaker: "Moi"),
                     TranscriptSegment(start: 2.1, end: 3, text: "Salut", speaker: "Mélissa")]
        let merged = TranscriptSegment.merged(parts)
        check("Regroupement des phrases", merged.count == 2 && merged[0].text == "Bonjour à tous",
              "Résultat : \(merged.map(\.text))")

        // Données : encodage / décodage d'une tâche.
        let item = ActionItem(task: "Envoyer le devis", owner: "Mélissa")
        let decoded: [ActionItem]? = JSONCoding.decode(JSONCoding.encode([item]))
        check("Lecture et écriture des données", decoded?.first?.task == item.task, "Les tâches ne se relisent pas correctement.")

        // Recherche par le sens.
        let score = SemanticSearch.similarity("prix du contrat", "tarif de l'abonnement")
        check("Recherche par le sens", score != nil, "Le modèle de sens de la langue n'est pas disponible sur cet appareil (la recherche par mots-clés reste active).")

        // IA.
        check("IA disponible pour les résumés", Summarizer.unavailableReason == nil, Summarizer.unavailableReason)
        #if os(macOS)
        check("IA locale (Ollama) prête", await LocalLLM.refresh(), LocalLLM.statusText)
        #endif
        return out
    }
}
