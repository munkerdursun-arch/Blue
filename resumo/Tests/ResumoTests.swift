import SwiftData
import AVFoundation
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

// MARK: - Lot 5

@Test func redactorMasksSensitiveData() {
    let text = "Appelle le 06 12 34 56 78 ou écris à test@exemple.fr, IBAN FR76 3000 6000 0112 3456 7890 189, au 12 rue des Lilas."
    let out = Redactor.redact(text)
    #expect(!out.contains("06 12 34 56 78"))
    #expect(!out.contains("test@exemple.fr"))
    #expect(!out.contains("FR76 3000"))
    #expect(!out.contains("rue des Lilas"))
    #expect(out.contains("[téléphone masqué]"))
}

@Test func backupEncryptionRoundTrip() throws {
    let data = Data("notes secrètes".utf8)
    let sealed = try BackupCrypto.encrypt(data, password: "motdepasse1")
    #expect(sealed != data)
    #expect(try BackupCrypto.decrypt(sealed, password: "motdepasse1") == data)
    #expect(throws: BackupCrypto.CryptoError.self) { try BackupCrypto.decrypt(sealed, password: "mauvais") }
}

@Test func analysisCountsTalkTimeAndUnansweredQuestions() {
    let segments = [
        TranscriptSegment(start: 0, end: 30, text: "On valide le budget ?", speaker: "Anne"),
        TranscriptSegment(start: 30, end: 40, text: "Oui, euh, on valide.", speaker: "Moi"),
        TranscriptSegment(start: 40, end: 50, text: "Et la date de livraison ?", speaker: "Anne"),
        TranscriptSegment(start: 50, end: 60, text: "Je regarde aussi le planning.", speaker: "Anne"),
    ]
    let analysis = MeetingAnalysis(segments: segments, me: "Moi")
    #expect(analysis.shares.first?.speaker == "Anne")
    #expect(analysis.questions.count == 2)
    #expect(analysis.unanswered.count == 1)
}

@Test func keyFiguresAndSeriesKey() {
    let figures = KeyFigures.extract(from: [TranscriptSegment(start: 5, end: 9, text: "Le devis est à 12 500 € et 30 % d'acompte.", speaker: "A")])
    #expect(figures.contains { $0.text.contains("12 500") })
    #expect(figures.contains { $0.text.contains("30 %") })
    #expect(MeetingSeries.key(for: "Point équipe du 12/03") == MeetingSeries.key(for: "Point équipe du 19/03"))
}

@Test func termSuggestionsFindAcronyms() {
    let text = "On passe par le CRM. Le CRM doit être prêt. On installe Kubernetes. Avec Kubernetes on gagne du temps."
    let found = TermSuggester.candidates(in: text, known: [])
    #expect(found.contains("CRM"))
    #expect(found.contains("Kubernetes"))
}

// MARK: - Écriture audio robuste

@Test func resilientWriterNeverLeavesAnEmptyFile() async throws {
    for rate in [48_000.0, 192_000.0] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("resilient-\(Int(rate))-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try #require(AudioFiles.monoFormat(sampleRate: rate))
        let writer = try ResilientAudioWriter(url: url, format: format)
        // 2 s de son (440 Hz) par tampons de 4096 échantillons.
        var written = 0
        while written < Int(rate * 2) {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
            buffer.frameLength = 4096
            let data = try #require(buffer.floatChannelData?[0])
            for i in 0..<4096 { data[i] = 0.3 * sin(2 * .pi * 440 * Float(written + i) / Float(rate)) }
            writer.write(buffer)
            written += 4096
        }
        writer.close()
        await ResilientAudioWriter.finalize(url: url)
        let file = try AVAudioFile(forReading: url)
        let seconds = Double(file.length) / file.processingFormat.sampleRate
        #expect(seconds > 1.8, "fréquence \(rate) : \(seconds) s")
    }
}

// MARK: - Sauvegarde et restauration

@MainActor
@Test func backupRoundTripRestoresEverything() throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    // Les conteneurs doivent rester en vie tant que leurs contextes servent.
    let sourceContainer = try ModelContainer(for: Meeting.self, Folder.self, PreparedMeeting.self, configurations: config)
    let source = sourceContainer.mainContext
    let folder = Folder(name: "Travail")
    source.insert(folder)
    let note = Meeting(title: "Point client", language: .french)
    note.summary = "Résumé"
    note.folderID = folder.id.uuidString
    note.isFavorite = true
    note.micAudio = Data([1, 2, 3, 4])
    note.segments = [TranscriptSegment(start: 0, end: 2, text: "Bonjour", speaker: "Moi")]
    source.insert(note)

    let backup = BackupExport(meetings: [note], folders: [folder], includeAudio: true)
    let sealed = try BackupCrypto.encrypt(backup.jsonData, password: "motdepasse1")
    let file = try BackupImporter.decode(sealed, password: "motdepasse1")

    let targetContainer = try ModelContainer(for: Meeting.self, Folder.self, PreparedMeeting.self,
                                             configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    let target = targetContainer.mainContext
    let result = try BackupImporter.restore(file, context: target)
    #expect(result.added == 1 && result.folders == 1)
    let restored = try #require(try target.fetch(FetchDescriptor<Meeting>()).first)
    #expect(restored.id == note.id && restored.summary == "Résumé" && restored.isFavorite)
    #expect(restored.micAudio == Data([1, 2, 3, 4]))
    #expect(restored.segments.first?.text == "Bonjour")
    #expect(restored.folderID == folder.id.uuidString)
    // Deuxième restauration : rien n'est dupliqué.
    #expect(try BackupImporter.restore(file, context: target).skipped == 1)
    #expect(try target.fetchCount(FetchDescriptor<Meeting>()) == 1)
}

// MARK: - Ordre du jour

@Test func agendaParserReadsBulletsNumbersAndDurations() {
    let text = """
    Ordre du jour
    1. Budget 2027 (15 min)
    2) Recrutement – 10 mn
    • Point chantier
    9h30 - 9h50 : Questions diverses
    """
    let items = AgendaParser.parse(text)
    #expect(items.map(\.title) == ["Budget 2027", "Recrutement", "Point chantier", "Questions diverses"])
    #expect(items.map(\.minutes) == [15, 10, 0, 20])
}

@Test func agendaTrackerSuggestsTheSpokenPoint() {
    let items = [AgendaItem(title: "Budget annuel"), AgendaItem(title: "Recrutement du commercial"), AgendaItem(title: "Planning des congés")]
    let spoken = "Bon, parlons du recrutement : le commercial arrive en mars"
    #expect(AgendaTracker.suggestion(recentText: spoken, items: items, current: 0) == 1)
    #expect(AgendaTracker.suggestion(recentText: "on continue sur le budget annuel", items: items, current: 0) == nil)
}

@Test func agendaReportsAreParsed() {
    let answer = """
    ### 1
    Statut : traité
    - Budget validé
    ### 2
    Statut : non traité
    """
    let blocks = AgendaAI.headedBlocks(answer)
    #expect(blocks.count == 2)
    #expect(AgendaAI.parseReport(blocks[0].1).coverage == .covered)
    #expect(AgendaAI.parseReport(blocks[1].1).coverage == .missed)
    #expect(AgendaAI.numberedBlocks("1. Revoir le devis\n2. Demander le planning").map(\.0) == [0, 1])
    // Les anciennes notes (sans champ) restent lisibles.
    #expect(Agenda.from(json: #"{"items":[{"title":"A"}]}"#).items.first?.coverage == .unknown)
}

// MARK: - Lot 7

@MainActor
@Test func duplicateRecordingsAreFoundAndMerged() throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    let container = try ModelContainer(for: Meeting.self, Folder.self, PreparedMeeting.self, configurations: config)
    let context = container.mainContext
    let start = Date()
    let mac = Meeting(title: "Point hebdo", language: .french)
    mac.createdAt = start
    mac.duration = 600
    mac.transcriptText = String(repeating: "texte complet ", count: 50)
    mac.decisions = ["Valider le budget"]
    let phone = Meeting(title: "Mémo", language: .french)
    phone.createdAt = start.addingTimeInterval(20)
    phone.duration = 560
    phone.transcriptText = "court"
    phone.decisions = ["valider le budget", "Recruter un stagiaire"]
    phone.highlights = [10]
    phone.actionItems = [ActionItem(task: "Envoyer le devis")]
    let other = Meeting(title: "Autre", language: .french)
    other.createdAt = start.addingTimeInterval(3600)
    other.duration = 600
    [mac, phone, other].forEach(context.insert)

    #expect(DuplicateFinder.twin(of: mac, in: [mac, phone, other])?.id == phone.id)
    #expect(DuplicateFinder.twin(of: other, in: [mac, phone, other]) == nil)

    let kept = DuplicateFinder.merge(phone, mac, context: context)
    #expect(kept.id == mac.id)
    #expect(kept.decisions == ["Valider le budget", "Recruter un stagiaire"])
    #expect(kept.highlights == [30])
    #expect(kept.actionItems.map(\.task) == ["Envoyer le devis"])
    #expect(phone.deletedAt != nil)
}

@MainActor
@Test func sharedNoteFileIsReadable() throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    let container = try ModelContainer(for: Meeting.self, Folder.self, PreparedMeeting.self, configurations: config)
    let note = Meeting(title: "Budget / 2027", language: .french)
    note.summary = "Résumé"
    note.isLocked = true
    note.folderID = UUID().uuidString
    container.mainContext.insert(note)
    let url = try SharedNoteFile.write(note)
    #expect(url.pathExtension == "resumo")
    #expect(!url.lastPathComponent.contains("/"))
    let file = try BackupImporter.decode(Data(contentsOf: url), password: nil)
    #expect(file.notes.first?.summary == "Résumé")
    #expect(file.notes.first?.full?.isLocked == false)
    #expect(file.notes.first?.full?.folderID == "")
}

@MainActor
@Test func spokenTextHasNoMarkdown() {
    #expect(SpeechReader.plain("## Titre\n**Gras** et _italique_") == " Titre\nGras et italique")
}

// MARK: - Lot 8

@MainActor
@Test func copilotRecognizesQuestionsAndUnownedTasks() {
    #expect(LiveCopilot.isQuestion("Combien coûtait le devis du traiteur ?"))
    #expect(LiveCopilot.isQuestion("On en est où sur le recrutement du commercial"))
    #expect(!LiveCopilot.isQuestion("Je pense que c'est une bonne idée."))
    #expect(LiveCopilot.isUnownedCommitment("Il faudra refaire la présentation pour le client", people: ["Mélissa"]))
    #expect(!LiveCopilot.isUnownedCommitment("Il faudra que Mélissa refasse la présentation", people: ["Mélissa"]))
    #expect(!LiveCopilot.isUnownedCommitment("Je m'en occupe, il faudra refaire la présentation", people: []))
}

@MainActor
@Test func copilotAndCommitmentLoopFindPastNotes() throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    let container = try ModelContainer(for: Meeting.self, Folder.self, PreparedMeeting.self, configurations: config)
    let old = Meeting(title: "Point traiteur", language: .french)
    old.createdAt = Date().addingTimeInterval(-7 * 86_400)
    old.decisions = ["Devis du traiteur validé à 4 200 euros"]
    old.actionItems = [ActionItem(task: "Envoyer le devis signé au traiteur", owner: "Mélissa")]
    let new = Meeting(title: "Suivi", language: .french)
    new.segments = [TranscriptSegment(start: 12, end: 15, text: "Le devis signé est envoyé au traiteur, c'est fait.", speaker: "Mélissa")]
    container.mainContext.insert(old)
    container.mainContext.insert(new)

    #expect(LiveCopilot.answer(to: "Combien coûtait le devis du traiteur ?", in: [old])?.contains("4 200") == true)
    let found = CommitmentLoop.completions(in: new, notes: [new, old])
    #expect(found.map(\.task.task) == ["Envoyer le devis signé au traiteur"])
    CommitmentLoop.markDone(found[0], context: container.mainContext)
    #expect(old.actionItems.first?.done == true)
    #expect(CommitmentLoop.nudgeText(ActionItem(task: "Envoyer le devis", owner: "Mélissa Martin"), note: old).contains("Mélissa"))
}

@Test func agendaParserReadsStructuredDocument() {
    let pdf = """
    ATELIER MÉCANIQUE & MÉTROLOGIE 3D — DOCUMENT DE TRAVAIL
    Ordre du Jour : Point Technique Usinage & Contrôle 3D
    Revue de lancement programme MMT, alignements pièce et trajectoires
    Date & Horaire Jeudi 14 mai 2026 — 09h30 à 10h30
    Lieu Salle Méthodes / Poste MMT
    Référence dossier REV-MET-2026-014 (Test) Animateur Responsable Méthodes
    Horaire Point abordé & Détails Intervenant Attendu
    09h30
    (5 min)
    1. Tour de table & bilan des urgences atelier
    Point rapide sur les pièces prioritaires en attente
    de validation MMT et la disponibilité de la machine
    de mesure.
    Chef d'équipe Usinage
    Planning du jour
    09h35
    (15 min)
    2. Revue des références (Datums) & alignement
    TouchDMIS
    Validation des faces d'appui sur le montage.
    Programmeur MMT
    Repère PCS figé
    09h50
    (15 min)
    3. Stratégie de palpage & sécurité outillage
    Vérification des dégagements autour des brides de serrage.
    Programmeur MMT & Technicien Régleur CN
    Gamme sécurisée
    10h05
    4. Analyse des écarts hors tolérance & dérives
    Examen des cotes sensibles (perpendicularité, H7/H8).
    Responsable Qualité & Technicien Régleur CN
    Plan d'actions
    Ordre du Jour — Réunion Technique Usinage & Métrologie 3D
    Page 1 of 2
    10h20
    5. Synthèse et prochaines étapes
    """
    let items = AgendaParser.parse(pdf)
    #expect(items.map(\.title) == ["Tour de table & bilan des urgences atelier",
                                   "Revue des références (Datums) & alignement TouchDMIS",
                                   "Stratégie de palpage & sécurité outillage",
                                   "Analyse des écarts hors tolérance & dérives",
                                   "Synthèse et prochaines étapes"])
    #expect(items.map(\.minutes) == [5, 15, 15, 15, 0])
    #expect(items[0].details.contains("Chef d'équipe"))
    #expect(!items[3].details.contains("Page 1"))

    let simple = AgendaParser.parse("Ordre du jour\n- Budget (15 min)\n• Date de livraison\n09h00\nLieu : salle B\n")
    #expect(simple.map(\.title) == ["Budget", "Date de livraison"])
    #expect(simple.map(\.minutes) == [15, 0])
}

@Test func agendaParserMatchesTimeColumnReadAfterTitles() {
    // Certains PDF rendent la colonne « Horaire » après le reste de la ligne, voire à la fin du tableau.
    let after = """
    1. Tour de table & bilan des urgences atelier
    Point rapide sur les pièces prioritaires.
    09h30
    (5 min)
    2. Revue des références (Datums) & alignement
    Validation des faces d'appui.
    09h35
    (15 min)
    3. Stratégie de palpage & sécurité outillage
    Vérification des dégagements.
    09h50
    (20 min)
    """
    #expect(AgendaParser.parse(after).map(\.minutes) == [5, 15, 20])

    let columns = """
    1. Tour de table
    2. Revue des références
    3. Stratégie de palpage
    09h30
    09h35
    09h50
    10h05
    """
    #expect(AgendaParser.parse(columns).map(\.minutes) == [5, 15, 15])
}

@Test func agendaParserReadsPDFColumnByColumn() {
    // Ordre réel rendu par PDFKit pour un tableau : colonne Horaire, puis Point, puis Intervenant / Attendu.
    let pdf = """
    Ordre du Jour : Point Technique Usinage & Contrôle 3D
    09h30
    (5 min)
    09h35
    (15 min)
    09h50
    (15 min)
    10h05
    (15 min)
    Horaire Point abordé & Détails Intervenant Attendu
    1. Tour de table & bilan des urgences atelier
    Point rapide sur les pièces prioritaires en attente
    de mesure.
    Chef d'équipe Usinage
    Planning du jour
    2. Revue des références (Datums) & alignement
    TouchDMIS
    Validation des faces d'appui sur le montage.
    3. Stratégie de palpage & sécurité outillage
    Vérification des dégagements autour des brides.
    4. Analyse des écarts hors tolérance & dérives
    Examen des cotes sensibles (perpendicularité, H7/H8).
    Programmeur MMT
    Repère PCS figé
    Responsable Qualité & Technicien Régleur CN
    Plan d'actions
    Page 1 of 2
    10h20
    (10 min)
    5. Décisions, responsabilités & clôture
    Attribution des actions correctives avec échéances.
    Responsable Métrologie
    Compte rendu validé
    """
    let items = AgendaParser.parse(pdf)
    #expect(items.map(\.minutes) == [5, 15, 15, 15, 10])
    #expect(items[3].details == "Examen des cotes sensibles (perpendicularité, H7/H8).")
    #expect(items[1].title == "Revue des références (Datums) & alignement TouchDMIS")
}

@Test func agendaParserReadsVisualOrderOfRealAgenda() {
    // Texte tel que le rend la lecture par position (AgendaImport.pdfText) sur un vrai ordre du jour :
    // horaire et titre sur la même ligne, durée sur la ligne d'après, colonnes de droite écartées.
    let text = """
    ATELIER MÉCANIQUE & MÉTROLOGIE 3D — DOCUMENT DE TEST
    Date & Horaire Jeudi 14 mai 2026 — 09h30
    à 10h30 (60 min)
    Lieu Salle Méthodes / Poste
    Déroulé de l'ordre du jour
    Point abordé & Détails
    09h30
    1. Tour de table & bilan des urgences atelier
    (5 min)
    Point rapide sur les pièces prioritaires en attente
    de mesure.
    09h35
    2. Revue des références (Datums) & alignement
    (15 min)
    TouchDMIS
    Validation des faces d'appui sur le montage,
    3-2-1 avant passage en mode automatique (DCC).
    09h50
    3. Stratégie de palpage & sécurité outillage
    (15 min)
    Vérification des dégagements autour des brides.
    10h05
    4. Analyse des écarts hors tolérance & dérives
    (15 min)
    Examen des cotes sensibles (perpendicularité, H7/H8).
    Point abordé & Détails
    10h20
    5. Décisions, responsabilités & clôture
    (10 min)
    Attribution des actions correctives avec échéances.
    """
    let items = AgendaParser.parse(text)
    #expect(items.map(\.minutes) == [5, 15, 15, 15, 10])
    #expect(items[1].title == "Revue des références (Datums) & alignement TouchDMIS")
    #expect(items[3].details == "Examen des cotes sensibles (perpendicularité, H7/H8).")
}

@Test func agendaParserReadsApplePDFOrder() {
    // Ordre exact rendu par PDFKit pour un tableau d'ordre du jour réel : colonne Horaire d'abord,
    // avec l'intervenant du 1er point glissé au milieu, puis les points, puis les autres intervenants.
    let text = """
    Date & Horaire Jeudi 14 mai 2026 — 09h30
    Lieu Salle Méthodes / Poste
    à 10h30 (60 min)
    Déroulé de l'ordre du jour
    Horaire Point abordé & Détails Intervenant Attendu
    09h30
    (5 min)
    Chef d'équipe
    Usinage
    Planning du jour
    09h35
    (15 min)
    09h50
    (15 min)
    10h05
    (15 min)
    1. Tour de table & bilan des urgences atelier
    Point rapide sur les pièces prioritaires en attente
    de mesure.
    2. Revue des références (Datums) & alignement
    TouchDMIS
    Validation des faces d'appui sur le montage,
    3-2-1 avant passage en mode automatique (DCC).
    3. Stratégie de palpage & sécurité outillage
    Vérification des dégagements autour des brides.
    4. Analyse des écarts hors tolérance & dérives
    Examen des cotes sensibles (perpendicularité,
    évaluation de la répétabilité de mesure.
    Programmeur MMT Repère PCS figé
    Gamme
    sécurisée
    Ordre du Jour — Réunion Technique Usinage & Métrologie 3D Page 1 of 2
    Horaire Point abordé & Détails Intervenant Attendu
    10h20
    (10 min)
    5. Décisions, responsabilités & clôture
    Attribution des actions correctives avec
    fixation du point de suivi de la série suivante.
    Responsable
    Métrologie
    Préparation demandée avant la séance
    """
    let items = AgendaParser.parse(text)
    #expect(items.count == 5)
    #expect(items.map(\.minutes) == [5, 15, 15, 15, 10])
    #expect(items[3].details == "Examen des cotes sensibles (perpendicularité, évaluation de la répétabilité de mesure.")
    #expect(items[4].details == "Attribution des actions correctives avec fixation du point de suivi de la série suivante.")
}
