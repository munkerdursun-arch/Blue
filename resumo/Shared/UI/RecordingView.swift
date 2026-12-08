import SwiftUI

/// Écran pendant l'enregistrement : chrono, titre modifiable, transcription en direct.
struct RecordingView: View {
    @Bindable var controller = RecordingController.shared

    var body: some View {
        VStack(spacing: 16) {
            header

            TextField("Titre de la réunion (facultatif)", text: $controller.title)
                .textFieldStyle(.roundedBorder)
                .disabled(!controller.isRecording)

            if let error = controller.lastError {
                Banner(text: error, systemImage: "exclamationmark.triangle")
            }

            transcript

            footer
        }
        .padding()
    }

    private var header: some View {
        HStack {
            Circle().fill(.red).frame(width: 10, height: 10)
                .opacity(controller.isRecording ? 1 : 0.3)
            if let start = controller.startDate, controller.isRecording {
                Text(start, style: .timer).font(.title2.monospacedDigit().weight(.semibold))
            } else {
                Text(statusText).font(.headline)
            }
            Spacer()
            Text("\(controller.language.flag) \(controller.language.label)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch controller.phase {
        case .starting: return "Démarrage…"
        case .processing(let step): return step
        default: return "Enregistrement"
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !controller.liveTranscription {
                        Banner(text: "La transcription en direct n'est pas disponible pour cette langue. Elle sera faite sur l'appareil avec Whisper à la fin de l'enregistrement.",
                               tint: .blue)
                    }
                    ForEach(controller.liveSegments) { segment in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(segment.speaker) · \(TimeFormat.clock(segment.start))")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(segment.text)
                        }
                    }
                    ForEach(controller.volatileText.sorted(by: { $0.key < $1.key }), id: \.key) { speaker, text in
                        if !text.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(speaker).font(.caption).foregroundStyle(.secondary)
                                Text(text).foregroundStyle(.secondary).italic()
                            }
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: controller.liveSegments.count) {
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        switch controller.phase {
        case .recording:
            RecordButton(isRecording: true) {
                Task { await controller.stop() }
            }
        case .processing, .starting:
            ProgressView()
        case .idle:
            EmptyView()
        }
    }
}
