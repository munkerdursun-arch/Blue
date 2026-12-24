import SwiftUI

/// « Mes modèles » : liste, création, modification et modèle par défaut.
struct TemplatesView: View {
    @State private var templates = TemplateStore.load()
    @AppStorage(TemplateStore.defaultKey) private var defaultID = ""
    @State private var editing: SummaryTemplate?

    var body: some View {
        Form {
            Section {
                Picker("Pour les nouveaux enregistrements", selection: $defaultID) {
                    Text("Résumé standard").tag("")
                    ForEach(templates) { Text($0.name).tag($0.id.uuidString) }
                }
            } footer: {
                Text("Un modèle garde tes réglages de résumé (longueur, langue, consignes). Dans une note, touche « Refaire » pour l'appliquer d'un seul geste.")
            }

            Section("Mes modèles") {
                ForEach(templates) { template in
                    Button { editing = template } label: {
                        HStack(spacing: 12) {
                            IconBadge(symbol: template.symbol, color: Theme.accent, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.name).foregroundStyle(.primary)
                                Text(summary(of: template)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            if template.id.uuidString == defaultID {
                                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    for i in offsets where templates[i].id.uuidString == defaultID { defaultID = "" }
                    templates.remove(atOffsets: offsets)
                    TemplateStore.save(templates)
                }
                Button {
                    editing = SummaryTemplate(name: "")
                } label: { Label("Nouveau modèle", systemImage: "plus") }
            }

            let missing = SummaryTemplate.presets.filter { preset in !templates.contains { $0.name == preset.name } }
            if !missing.isEmpty {
                Section {
                    ForEach(missing) { preset in
                        Button {
                            var copy = preset
                            copy.id = UUID()
                            templates.append(copy)
                            TemplateStore.save(templates)
                        } label: {
                            HStack(spacing: 12) {
                                IconBadge(symbol: preset.symbol, color: .secondary, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name).foregroundStyle(.primary)
                                    Text(preset.instructions).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ajouter le modèle \(preset.name)")
                    }
                } header: {
                    Text("Modèles prêts à l'emploi")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Mes modèles")
        .sheet(item: $editing) { template in
            TemplateEditor(template: template) { saved in
                if let i = templates.firstIndex(where: { $0.id == saved.id }) {
                    templates[i] = saved
                } else {
                    templates.append(saved)
                }
                TemplateStore.save(templates)
            }
        }
    }

    private func summary(of template: SummaryTemplate) -> String {
        let language = MeetingLanguage(rawValue: template.languageCode).map { "\($0.flag) \($0.label)" } ?? "Langue des réglages"
        let text = template.instructions.isEmpty ? "" : " · \(template.instructions)"
        return "\(template.length.label) · \(language)\(text)"
    }
}

struct TemplateEditor: View {
    @State var template: SummaryTemplate
    let onSave: (SummaryTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    private let symbols = ["wand.and.stars", "briefcase.fill", "bolt.fill", "person.3.fill", "graduationcap.fill",
                           "lightbulb.fill", "phone.fill", "chart.bar.fill", "heart.text.square.fill", "hammer.fill"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom (ex. Rendez-vous client)", text: $template.name)
                    Picker("Icône", selection: $template.symbol) {
                        ForEach(symbols, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                }
                Section("Réglages du résumé") {
                    Picker("Longueur", selection: $template.length) {
                        ForEach(SummaryTemplate.Length.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Langue", selection: $template.languageCode) {
                        Text("Langue des réglages").tag("")
                        ForEach(MeetingLanguage.allCases.filter { $0 != .auto }) { Text("\($0.flag) \($0.label)").tag($0.rawValue) }
                    }
                }
                Section {
                    TextField("ex. Sépare les sujets par client, mets en avant les chiffres et les risques",
                              text: $template.instructions, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("Consignes pour l'IA")
                } footer: {
                    Text("Sections voulues, ton, points à mettre en avant… L'IA n'invente rien : elle n'utilise que ce qui a été dit.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(template.name.isEmpty ? "Nouveau modèle" : template.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { onSave(template); dismiss() }
                        .disabled(template.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}
