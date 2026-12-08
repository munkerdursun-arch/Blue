import SwiftUI

/// Panneau de dictée rapide (iPhone : feuille ; Mac : dans la barre des menus).
struct DictationView: View {
    var dictation = DictationController.shared
    var autoStart = false
    @State private var copied = false

    var body: some View {
        VStack(spacing: 14) {
            Text(dictation.isRecording ? "Je t'écoute…" : dictation.isProcessing ? "Transcription…" : "Dictée")
                .font(.headline)

            ScrollView {
                Text(dictation.liveText.isEmpty ? "Parle, le texte apparaîtra ici." : dictation.liveText)
                    .foregroundStyle(dictation.liveText.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 120)

            if let error = dictation.lastError { Banner(text: error, systemImage: "exclamationmark.triangle") }

            if dictation.isProcessing {
                ProgressView()
            } else {
                RecordButton(isRecording: dictation.isRecording) {
                    copied = false
                    Task { await dictation.toggle() }
                }
            }

            if !dictation.isRecording, !dictation.lastResult.isEmpty, dictation.liveText == dictation.lastResult {
                Label("Copié dans le presse-papiers", systemImage: "doc.on.clipboard")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .task {
            if autoStart, !dictation.isRecording { await dictation.start() }
        }
    }
}
