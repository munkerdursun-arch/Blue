import SwiftData
import SwiftUI

/// Grille « Transformer en… » : un enregistrement devient compte rendu, e-mail, article…
struct FormatsGrid: View {
    let meeting: Meeting
    let onOpen: (NoteFormat) -> Void

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transforme cet enregistrement en document, sur l'appareil.")
                .font(.callout).foregroundStyle(.secondary)
            if let reason = Summarizer.unavailableReason {
                Banner(text: reason, systemImage: "exclamationmark.triangle")
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(NoteFormat.allCases) { format in
                    Button { onOpen(format) } label: { card(format) }
                        .buttonStyle(.plain)
                        .disabled(meeting.segments.isEmpty && meeting.summary.isEmpty)
                }
            }
        }
    }

    private func card(_ format: NoteFormat) -> some View {
        let done = meeting.formats[format.rawValue] != nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                IconBadge(symbol: format.symbol, color: Theme.color(format.colorName), size: 34)
                Spacer()
                if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            Text(format.label).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Text(format.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }
}

/// Résultat d'un format : génération, copie, partage, régénération. Mis en cache dans la note.
struct FormatResultView: View {
    @Bindable var meeting: Meeting
    let format: NoteFormat
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("customFormatPrompt") private var customPrompt = ""
    @State private var text = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if format == .custom { customEditor }
                    if let errorText { Banner(text: errorText, systemImage: "exclamationmark.triangle") }
                    if working {
                        HStack(spacing: 10) { ProgressView(); Text("Rédaction avec Apple Intelligence…") }
                            .frame(maxWidth: .infinity).card()
                    } else if !text.isEmpty {
                        Text(LocalizedStringKey(text))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    }
                }
                .padding()
            }
            .themedBackground()
            .navigationTitle(format.label)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if !text.isEmpty {
                        Button { copy() } label: { Label(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc") }
                        ShareLink(item: text) { Label("Partager", systemImage: "square.and.arrow.up") }
                        Button { Task { await generate() } } label: { Label("Régénérer", systemImage: "arrow.clockwise") }
                            .disabled(working)
                    }
                }
            }
            .task {
                if let cached = meeting.formats[format.rawValue] {
                    text = cached
                } else if format != .custom {
                    await generate()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 480)
        #endif
    }

    private var customEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ta consigne").font(.headline)
            TextField("ex. Résume en 3 tweets, ton humoristique", text: $customPrompt, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.plain)
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
            Button { Task { await generate() } } label: { Label("Générer", systemImage: "wand.and.stars") }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .disabled(customPrompt.trimmingCharacters(in: .whitespaces).isEmpty || working)
        }
        .card()
    }

    private func generate() async {
        working = true
        errorText = nil
        defer { working = false }
        do {
            let result = try await Summarizer.format(format, snapshot: meeting.snapshot,
                                                     customPrompt: customPrompt,
                                                     language: AppSettings.summaryLanguage)
            text = result
            var cache = meeting.formats
            cache[format.rawValue] = result
            meeting.formats = cache
            if format == .email { meeting.followUpEmail = result }
            try? context.save()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func copy() {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copied = true
        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
    }
}
