import SwiftUI
import Translation
import UniformTypeIdentifiers

/// Écran d'enregistrement : fond indigo, chrono, onde sonore, transcription en direct,
/// pause, « Marquer » un moment, catégorie rapide.
struct RecordingView: View {
    @Bindable var controller = RecordingController.shared
    @State private var confirmCancel = false
    @State private var writingNote = false
    @State private var noteText = ""
    @State private var showCamera = false
    @State private var showPhotoFile = false
    @State private var missed: String?
    @State private var missedLoading = false
    @State private var showLiveSummary = false
    @State private var consentHidden = false
    @State private var subtitles: [UUID: String] = [:]
    @State private var subtitleConfig: TranslationSession.Configuration?
    @State private var showScanner = false

    var body: some View {
        ZStack {
            Theme.recordingGradient.ignoresSafeArea()
            VStack(spacing: 18) {
                topBar
                timer
                LiveParticipantsBoard()
                Waveform(levels: controller.levels, paused: controller.isPaused || !controller.isRecording)
                    .frame(height: 70)
                TextField("", text: $controller.title, prompt: Text("Titre (facultatif)").foregroundStyle(.white.opacity(0.6)))
                    .multilineTextAlignment(.center)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .textFieldStyle(.plain)
                    .disabled(!controller.isRecording)
                categoryPicker
                if controller.isRecording && AppSettings.consentReminder && !controller.consentNoted && !consentHidden {
                    consentBanner
                }
                if controller.isRecording { toolsBar }
                if controller.isRecording && !controller.agenda.isEmpty { RecordingAgendaCard() }
                if controller.isRecording, LiveCopilot.shared.latest != nil { CopilotCard() }
                if let error = controller.lastError {
                    Banner(text: error, systemImage: "exclamationmark.triangle", tint: .white)
                        .foregroundStyle(.white)
                }
                if showLiveSummary { liveSummaryCard } else { transcriptCard }
                controls
            }
            .padding()
            .frame(maxWidth: 700)
        }
        .environment(\.colorScheme, .dark)
        .alert("Note", isPresented: $writingNote) {
            TextField("Ce que tu veux retenir", text: $noteText, axis: .vertical)
            Button("Ajouter") { controller.addNote(noteText); noteText = "" }
            Button("Annuler", role: .cancel) { noteText = "" }
        } message: { Text("Elle sera rangée au bon moment de la réunion et prise en compte dans le résumé.") }
        .alert("Ce que tu as manqué", isPresented: Binding(get: { missed != nil }, set: { if !$0 { missed = nil } })) {
            Button("OK", role: .cancel) { missed = nil }
        } message: { Text(missed ?? "") }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { data in controller.addPhoto(data) }.ignoresSafeArea()
        }
        #endif
        .fileImporter(isPresented: $showPhotoFile, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { controller.addPhoto(data) }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner { pages in pages.forEach { controller.addPhoto($0, caption: "Document scanné") } }
                .ignoresSafeArea()
        }
        #endif
        .translationTask(subtitleConfig) { session in await translateSubtitles(session) }
        .onChange(of: controller.liveSegments.count) { _, _ in
            refreshSubtitles()
            controller.updateAgendaSuggestion()
        }
        .confirmationDialog("Abandonner l'enregistrement ?", isPresented: $confirmCancel) {
            Button("Abandonner", role: .destructive) { Task { await controller.cancel() } }
        } message: { Text("L'audio enregistré sera supprimé.") }
    }

    // MARK: - En-tête

    private var topBar: some View {
        HStack {
            if controller.isRecording {
                Button { confirmCancel = true } label: { Image(systemName: "xmark").font(.headline) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Abandonner")
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(controller.isPaused ? Color.orange : Theme.record).frame(width: 8, height: 8)
                Text(statusText).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.white.opacity(0.15), in: Capsule())
            Spacer()
            if controller.isRecordingScreen {
                Label("Écran", systemImage: "rectangle.dashed.badge.record")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.record.opacity(0.85), in: Capsule())
            }
            Text("\(controller.language.flag)").font(.title3)
        }
        .foregroundStyle(.white)
    }

    private var statusText: String {
        switch controller.phase {
        case .starting: return "Démarrage…"
        case .processing(let step): return step
        case .recording: return controller.isPaused ? "En pause" : "Enregistrement"
        case .idle: return ""
        }
    }

    private var timer: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(TimeFormat.clock(controller.elapsed(at: context.date)))
                .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .opacity(controller.isPaused ? 0.6 : 1)
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NoteCategory.allCases) { category in
                    let selected = controller.category == category
                    Button { controller.category = selected ? nil : category } label: {
                        Label(category.label, systemImage: category.symbol)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(selected ? Theme.accent : .white)
                            .background(selected ? Color.white : Color.white.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .disabled(!controller.isRecording)
    }

    // MARK: - Outils pendant l'enregistrement

    private var toolsBar: some View {
        HStack(spacing: 8) {
            toolButton("Note\(noteCount)", "square.and.pencil") { writingNote = true }
            #if os(iOS)
            toolButton("Photo\(photoCount)", "camera") { showCamera = true }
            if DocumentScanner.isSupported { toolButton("Scan", "doc.viewfinder") { showScanner = true } }
            #else
            toolButton("Image\(photoCount)", "photo") { showPhotoFile = true }
            #endif
            Menu {
                Button("Les 2 dernières minutes") { miss(2) }
                Button("Les 5 dernières minutes") { miss(5) }
                Button("Les 10 dernières minutes") { miss(10) }
            } label: {
                toolLabel(missedLoading ? "Un instant…" : "J'ai manqué ?", "questionmark.bubble")
            }
            .menuStyle(.button).buttonStyle(.plain)
            .disabled(missedLoading || Summarizer.unavailableReason != nil)
            toolButton(showLiveSummary ? "Transcription" : "Résumé", showLiveSummary ? "text.alignleft" : "sparkles") {
                showLiveSummary.toggle()
                if showLiveSummary { Task { await controller.refreshLiveSummary(force: controller.liveSummary.isEmpty) } }
            }
        }
    }

    private var noteCount: String {
        let n = controller.timedNotes.filter { $0.photoIndex == nil }.count
        return n == 0 ? "" : " (\(n))"
    }
    private var photoCount: String { controller.photos.isEmpty ? "" : " (\(controller.photos.count))" }

    private func miss(_ minutes: Double) {
        missedLoading = true
        Task {
            missed = await controller.whatDidIMiss(minutes: minutes)
            missedLoading = false
        }
    }

    private func toolButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolLabel(title, symbol) }.buttonStyle(.plain)
    }

    private func toolLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .foregroundStyle(.white)
            .background(.white.opacity(0.15), in: Capsule())
    }

    private var liveSummaryCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Résumé en direct", systemImage: "sparkles").font(.headline)
                    Spacer()
                    if controller.liveSummaryUpdating { ProgressView().tint(.white).controlSize(.small) }
                    Button { Task { await controller.refreshLiveSummary(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain)
                        .disabled(controller.liveSummaryUpdating)
                }
                Text(controller.liveSummary.isEmpty
                     ? "Le résumé apparaît après quelques minutes de parole, puis se met à jour toutes les 3 minutes environ."
                     : controller.liveSummary)
                    .foregroundStyle(.white.opacity(controller.liveSummary.isEmpty ? 0.6 : 1))
                    .textSelection(.enabled)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Transcription en direct

    private var transcriptCard: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !controller.liveTranscription {
                        Label("Transcription en direct indisponible pour cette langue : elle sera faite à la fin, sur l'appareil.", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.white.opacity(0.8))
                    } else if controller.liveSegments.isEmpty && controller.volatileText.values.allSatisfy(\.isEmpty) {
                        Text("Parle, la transcription s'affiche ici…").foregroundStyle(.white.opacity(0.6))
                    }
                    ForEach(controller.liveSegments) { segment in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(segment.speaker) · \(TimeFormat.clock(segment.start))")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            Text(segment.text).foregroundStyle(.white)
                            if let translated = subtitles[segment.id] {
                                Text("\(AppSettings.subtitleLanguage.flag) \(translated)")
                                    .font(.callout).foregroundStyle(.yellow.opacity(0.9))
                            }
                        }
                    }
                    ForEach(controller.volatileText.sorted(by: { $0.key < $1.key }), id: \.key) { speaker, text in
                        if !text.isEmpty {
                            Text(text).foregroundStyle(.white.opacity(0.6)).italic()
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .onChange(of: controller.liveSegments.count) {
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    // MARK: - Consentement (#28) et sous-titres traduits (#12)

    private var consentBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Pense à prévenir les participants", systemImage: "hand.raised.fill").font(.subheadline.weight(.semibold))
            Text("« J'enregistre pour faire le compte rendu, ça vous va ? »").font(.callout).italic()
            HStack {
                Button { controller.consentNoted = true } label: { Label("Accord obtenu", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent).tint(.green)
                Button("Masquer") { consentHidden = true }.buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }

    private func refreshSubtitles() {
        guard AppSettings.liveSubtitles, controller.isRecording, AppSettings.subtitleLanguage != controller.language else { return }
        let source = controller.language.translationLanguage
        let target = Locale.Language(identifier: AppSettings.subtitleLanguage.whisperCode ?? "en")
        if subtitleConfig?.source == source && subtitleConfig?.target == target {
            subtitleConfig?.invalidate()
        } else {
            subtitleConfig = TranslationSession.Configuration(source: source, target: target)
        }
    }

    private func translateSubtitles(_ session: TranslationSession) async {
        let pending = controller.liveSegments.suffix(6).filter { subtitles[$0.id] == nil }
        guard !pending.isEmpty else { return }
        let requests = pending.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id.uuidString) }
        guard let responses = try? await session.translations(from: requests) else { return }
        for r in responses {
            if let id = r.clientIdentifier.flatMap(UUID.init(uuidString:)) { subtitles[id] = r.targetText }
        }
    }

    // MARK: - Commandes

    @ViewBuilder private var controls: some View {
        switch controller.phase {
        case .recording:
            HStack(spacing: 34) {
                roundButton(symbol: controller.isPaused ? "play.fill" : "pause.fill",
                            label: controller.isPaused ? "Reprendre" : "Pause") { controller.togglePause() }
                Button { Task { await controller.stop() } } label: {
                    ZStack {
                        Circle().fill(.white).frame(width: 78, height: 78)
                        RoundedRectangle(cornerRadius: 8).fill(Theme.record).frame(width: 28, height: 28)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Terminer l'enregistrement")
                roundButton(symbol: "flag.fill", label: "Marquer \(controller.highlights.isEmpty ? "" : "(\(controller.highlights.count))")") {
                    controller.addHighlight()
                }
                .disabled(controller.isPaused)
            }
            .padding(.bottom, 8)
        case .processing, .starting:
            ProgressView().tint(.white).controlSize(.large).padding(.bottom, 20)
        case .idle:
            EmptyView()
        }
    }

    private func roundButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(.white.opacity(0.18), in: Circle())
                Text(label).font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

/// Barres d'onde sonore à partir des derniers niveaux du micro (0…1).
struct Waveform: View {
    let levels: [Float]
    var paused = false

    var body: some View {
        GeometryReader { geo in
            let count = max(levels.count, 1)
            let spacing: CGFloat = 3
            let width = max(2, (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule()
                        .fill(.white.opacity(paused ? 0.35 : 0.9))
                        .frame(width: width, height: max(4, geo.size.height * CGFloat(level)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.linear(duration: 0.08), value: levels)
        }
        .accessibilityHidden(true)
    }
}

#if os(iOS)
import UIKit

import VisionKit

/// Scanner de documents (#17) : recadrage automatique ; le texte de chaque page est lu
/// sur l'appareil (comme les photos) et retrouvé dans la note.
struct DocumentScanner: UIViewControllerRepresentable {
    let onPages: ([Data]) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.85) }
            parent.onPages(pages)
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.dismiss() }
    }
}

/// Appareil photo (pour photographier un tableau blanc ou une diapositive).
struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.85) {
                parent.onPhoto(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
#endif
