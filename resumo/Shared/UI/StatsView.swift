import Charts
import SwiftData
import SwiftUI

/// Statistiques : volume, durée, mots, tâches, série de jours, catégories, tags.
struct StatsView: View {
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var notes: [Meeting]

    private struct DayPoint: Identifiable { let day: Date; let minutes: Double; var id: Date { day } }
    private struct CategoryPoint: Identifiable { let category: NoteCategory; let count: Int; var id: String { category.rawValue } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if notes.isEmpty {
                    ContentUnavailableView("Pas encore de statistiques", systemImage: "chart.bar.xaxis",
                                           description: Text("Enregistre quelques notes pour voir ton activité."))
                        .padding(.top, 60)
                } else {
                    kpis
                    activityChart
                    weeksChart
                    projectsTime
                    categoriesChart
                    topTags
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 120)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .themedBackground()
        .navigationTitle("Statistiques")
    }

    // MARK: - Chiffres clés

    private var kpis: some View {
        let totalSeconds = notes.reduce(0) { $0 + $1.duration }
        let words = notes.reduce(0) { $0 + $1.transcriptText.split(whereSeparator: \.isWhitespace).count }
        let tasks = notes.flatMap(\.actionItems)
        let done = tasks.filter(\.done).count
        let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            kpi("\(notes.count)", "notes", "waveform", Theme.accent)
            kpi(TimeFormat.duration(totalSeconds), "enregistrées", "clock.fill", .blue)
            kpi(words.formatted(.number.notation(.compactName)), "mots transcrits", "text.word.spacing", .purple)
            kpi("\(done)/\(tasks.count)", "tâches faites", "checkmark.circle.fill", .green)
            kpi("\(streak)", streak > 1 ? "jours d'affilée" : "jour d'affilée", "flame.fill", .orange)
            kpi(TimeFormat.duration(notes.isEmpty ? 0 : totalSeconds / Double(notes.count)), "durée moyenne", "timer", .teal)
        }
        .padding(.top, 4)
    }

    private func kpi(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IconBadge(symbol: symbol, color: color, size: 30)
            Text(value).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }

    /// Jours consécutifs avec au moins un enregistrement, jusqu'à aujourd'hui (ou hier).
    private var streak: Int {
        let calendar = Calendar.current
        let days = Set(notes.map { calendar.startOfDay(for: $0.createdAt) })
        var day = calendar.startOfDay(for: Date())
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    // MARK: - Graphiques

    private var activityChart: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let points: [DayPoint] = (0..<14).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let minutes = notes.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }.reduce(0) { $0 + $1.duration } / 60
            return DayPoint(day: day, minutes: minutes)
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Minutes enregistrées · 14 jours").font(.headline)
            Chart(points) { point in
                BarMark(x: .value("Jour", point.day, unit: .day), y: .value("Minutes", point.minutes))
                    .foregroundStyle(Theme.accent.gradient)
                    .cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.narrow))
                }
            }
            .frame(height: 180)
        }
        .card()
    }

    // MARK: - Temps par semaine et par projet (#24)

    private struct WeekPoint: Identifiable { let week: Date; let hours: Double; var id: Date { week } }

    private var weeksChart: some View {
        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let points: [WeekPoint] = (0..<8).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            let seconds = notes.filter { $0.createdAt >= start && $0.createdAt < end }.reduce(0) { $0 + $1.duration }
            return WeekPoint(week: start, hours: seconds / 3600)
        }
        let current = points.last?.hours ?? 0
        let previous = points.dropLast().last?.hours ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Heures en réunion · 8 semaines").font(.headline)
                Spacer()
                if previous > 0 {
                    let delta = Int(((current - previous) / previous * 100).rounded())
                    Text("\(delta >= 0 ? "+" : "")\(delta) % vs sem. dernière")
                        .font(.caption).foregroundStyle(delta > 0 ? .orange : .green)
                }
            }
            Chart(points) { point in
                BarMark(x: .value("Semaine", point.week, unit: .weekOfYear), y: .value("Heures", point.hours))
                    .foregroundStyle(Color.blue.gradient)
                    .cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 1)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .frame(height: 160)
            .accessibilityLabel("Cette semaine : \(String(format: "%.1f", current)) heures")
        }
        .card()
    }

    @ViewBuilder private var projectsTime: some View {
        let monthAgo = Date().addingTimeInterval(-30 * 86_400)
        let recent = notes.filter { $0.createdAt >= monthAgo && !$0.project.isEmpty }
        let byProject = Dictionary(grouping: recent, by: \.project)
            .map { (name: $0.key, seconds: $0.value.reduce(0) { $0 + $1.duration }, count: $0.value.count) }
            .sorted { $0.seconds > $1.seconds }
            .prefix(8)
        if !byProject.isEmpty {
            let maxSeconds = byProject.first?.seconds ?? 1
            VStack(alignment: .leading, spacing: 8) {
                Text("Temps par projet · 30 jours").font(.headline)
                ForEach(Array(byProject), id: \.name) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(p.name).font(.callout.weight(.medium))
                            Spacer()
                            Text("\(TimeFormat.duration(p.seconds)) · \(p.count) note\(p.count > 1 ? "s" : "")")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        GeometryReader { geo in
                            Capsule().fill(.teal.opacity(0.15)).overlay(alignment: .leading) {
                                Capsule().fill(.teal).frame(width: max(4, geo.size.width * p.seconds / max(maxSeconds, 1)))
                            }
                        }
                        .frame(height: 6)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }

    private var categoriesChart: some View {
        let points = NoteCategory.allCases.compactMap { category -> CategoryPoint? in
            let count = notes.filter { $0.category == category }.count
            return count > 0 ? CategoryPoint(category: category, count: count) : nil
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Par catégorie").font(.headline)
            HStack(spacing: 20) {
                Chart(points) { point in
                    SectorMark(angle: .value("Notes", point.count), innerRadius: .ratio(0.6), angularInset: 2)
                        .foregroundStyle(Theme.color(point.category.colorName))
                        .cornerRadius(4)
                }
                .frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(points) { point in
                        HStack(spacing: 8) {
                            Image(systemName: point.category.symbol).foregroundStyle(Theme.color(point.category.colorName)).frame(width: 18)
                            Text(point.category.pluralLabel)
                            Spacer()
                            Text("\(point.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .card()
    }

    @ViewBuilder private var topTags: some View {
        let tags = TagStats.top(notes, limit: 12)
        if !tags.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tags les plus utilisés").font(.headline)
                FlowLayout(spacing: 6) {
                    ForEach(tags, id: \.tag) { item in Chip(text: "#\(item.tag) · \(item.count)") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}
