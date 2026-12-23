import Foundation
import Testing
@testable import Resumo

/// Tests automatiques (#30) : briques internes sans IA ni réseau.
/// Lancer : xcodebuild test -scheme ResumoMac -destination 'platform=macOS'
@MainActor
struct ResumoTests {
    @Test func voiceprintCosine() {
        let a: [Float] = [0.2, 0.5, -0.1, 0.9]
        #expect(abs(VoiceprintStore.cosine(a, a) - 1) < 0.0001)
        #expect(VoiceprintStore.cosine(a, a.map { -$0 }) < 0)
        #expect(VoiceprintStore.cosine(a, [1, 2]) == -1)   // tailles différentes
    }

    @Test func mergedSegmentsKeepSpeakers() {
        let parts = [TranscriptSegment(start: 0, end: 1, text: "Bonjour", speaker: "Moi"),
                     TranscriptSegment(start: 1.2, end: 2, text: "à tous", speaker: "Moi"),
                     TranscriptSegment(start: 2.1, end: 3, text: "Salut", speaker: "Mélissa")]
        let merged = TranscriptSegment.merged(parts)
        #expect(merged.count == 2)
        #expect(merged[0].text == "Bonjour à tous")
        #expect(merged[1].speaker == "Mélissa")
    }

    @Test func mergedConfidenceIsWeighted() {
        var a = TranscriptSegment(start: 0, end: 1, text: "aaaa", speaker: "Moi"); a.confidence = 1
        var b = TranscriptSegment(start: 1, end: 2, text: "bbbb", speaker: "Moi"); b.confidence = 0
        let merged = TranscriptSegment.merged([a, b])
        #expect(merged.count == 1)
        #expect(abs((merged[0].confidence ?? -1) - 0.5) < 0.0001)
    }

    @Test func crc32KnownValue() {
        // Valeur de référence du CRC-32 de « 123456789 ».
        #expect(ZipWriter.crc32(Data("123456789".utf8)) == 0xCBF43926)
    }

    @Test func wordDocumentIsZip() {
        let snap = MeetingSnapshot(title: "Point <projet> & suite", createdAt: Date(), duration: 60, attendees: "Mélissa",
                                   language: .french, summary: "Résumé", keyPoints: ["Un"], actionItems: [ActionItem(task: "Faire")],
                                   segments: [], translatedText: "")
        let data = WordDocument.data(for: snap)
        #expect(data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]))   // signature ZIP « PK »
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("&lt;projet&gt; &amp; suite"))      // XML échappé
        #expect(text.contains("word/document.xml"))
    }

    @Test func searchFiltersByPeriodAndTasks() {
        let old = Meeting(title: "Ancienne", language: .french)
        old.createdAt = Date().addingTimeInterval(-90 * 24 * 3600)
        let recent = Meeting(title: "Récente", language: .french)
        recent.actionItems = [ActionItem(task: "Envoyer le devis")]
        var filters = SearchFilters()
        filters.period = .month
        #expect(filters.apply([old, recent]).map(\.title) == ["Récente"])
        filters = SearchFilters()
        filters.onlyOpenTasks = true
        #expect(filters.apply([old, recent]).map(\.title) == ["Récente"])
    }

    @Test func commitmentsFindOpenTasksOfPeople() {
        let before = Meeting(title: "Lundi", language: .french)
        before.createdAt = Date().addingTimeInterval(-3600)
        before.actionItems = [ActionItem(task: "Envoyer le devis", owner: "Mélissa"), ActionItem(task: "Autre", owner: "Paul")]
        let open = Commitments.open(for: ["Mélissa Martin"], before: Date(), in: [before])
        #expect(open.map(\.task.task) == ["Envoyer le devis"])
    }

    @Test func personNamesExcludeLabels() {
        #expect(PeopleIndex.isPerson("Mélissa"))
        #expect(!PeopleIndex.isPerson("Intervenant 2"))
        #expect(!PeopleIndex.isPerson("Moi"))
        #expect(PeopleIndex.matches("Mélissa", "melissa martin"))
    }
}
