import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Identité visuelle de Résumo : fond crème, accent indigo, cartes blanches arrondies.
/// Chaque couleur a sa variante sombre.
enum Theme {
    static let accent = Color.dynamic(light: (0.31, 0.27, 0.90), dark: (0.55, 0.52, 1.00))
    static let accentSoft = Color.dynamic(light: (0.91, 0.90, 0.99), dark: (0.20, 0.19, 0.36))
    static let background = Color.dynamic(light: (0.965, 0.957, 0.933), dark: (0.07, 0.07, 0.09))
    static let card = Color.dynamic(light: (1, 1, 1), dark: (0.13, 0.13, 0.16))
    static let cardBorder = Color.dynamic(light: (0.90, 0.89, 0.86), dark: (0.20, 0.20, 0.24))
    static let record = Color(red: 0.90, green: 0.27, blue: 0.29)
    static let recordingGradient = LinearGradient(
        colors: [Color(red: 0.20, green: 0.16, blue: 0.62), Color(red: 0.36, green: 0.22, blue: 0.85)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let cornerRadius: CGFloat = 20

    /// Couleur stable pour un nom de personne (pastilles).
    static func color(for name: String) -> Color {
        let palette: [Color] = [accent, .teal, .orange, .pink, .purple, .blue, .green, .indigo]
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    /// Couleur nommée (dossiers, catégories, formats).
    static func color(_ name: String) -> Color {
        switch name {
        case "blue": return .blue
        case "teal": return .teal
        case "green": return .green
        case "yellow": return .yellow
        case "orange": return .orange
        case "red": return .red
        case "pink": return .pink
        case "purple": return .purple
        case "mint": return .mint
        case "gray": return .gray
        default: return accent
        }
    }
}

extension Color {
    /// Couleur qui change selon le mode clair / sombre (iPhone et Mac).
    static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        #if os(iOS)
        return Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }
}

// MARK: - Composants de style

/// Carte blanche arrondie, comme dans la bibliothèque de Voicely.
struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }

    /// Fond crème de l'appli, sous les listes et défilements.
    func themedBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}

/// Pastille d'icône sur fond teinté (collections, dossiers, formats).
struct IconBadge: View {
    let symbol: String
    var color: Color = Theme.accent
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

/// Titre de section en petites capitales (« DOSSIERS »).
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.footnote.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            trailing()
        }
        .padding(.top, 8)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// Petite étiquette arrondie (tag, catégorie, dossier).
struct Chip: View {
    let text: String
    var symbol: String? = nil
    var color: Color = Theme.accent
    var filled = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
            Text(text).font(.caption.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .foregroundStyle(filled ? .white : color)
        .background(filled ? color : color.opacity(0.12), in: Capsule())
    }
}

/// Bouton secondaire en capsule teintée (« + Nouveau dossier »).
struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(Theme.accent)
            .background(Theme.accentSoft, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Mise en page qui passe à la ligne (pour les tags).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
