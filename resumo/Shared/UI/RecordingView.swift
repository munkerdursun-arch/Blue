import SwiftUI

/// Écran d'enregistrement : fond indigo, chrono, onde sonore, transcription en direct,
/// pause, « Marquer » un moment, catégorie rapide.
struct RecordingView: View {
    @Bindable var controller = RecordingController.shared
    @State private var confirmCancel = false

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
                if let error = controller.lastError {
                    Banner(text: error, systemImage: "exclamationmark.triangle", tint: .white)
                        .foregroundStyle(.white)
                }
                transcriptCard
                controls
            }
            .padding()
            .frame(maxWidth: 700)
        }
        .environment(\.colorScheme, .dark)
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
