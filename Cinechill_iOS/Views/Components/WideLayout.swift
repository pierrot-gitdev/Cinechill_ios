//
//  WideLayout.swift
//  Cinechill_iOS
//

import SwiftUI

// MARK: - L'iPad

/// Tout ce qui distingue l'iPad de l'iPhone passe par ce fichier.
///
/// La règle : on ne demande jamais quel appareil c'est, seulement si la fenêtre
/// est large. L'iPhone reste en portrait, donc toujours en classe `.compact` ;
/// une fenêtre d'iPad étroite (Split View, Stage Manager) l'est aussi, et
/// reçoit alors l'écran de l'iPhone tel quel. Une feuille l'est également,
/// quelle que soit la fenêtre derrière elle.
extension Optional where Wrapped == UserInterfaceSizeClass {
    var isWide: Bool { self == .regular }
}

enum Wide {
    /// Ce qui se lit ou se remplit : réglages, formulaires, listes de lignes.
    static let reading: CGFloat = 640
    /// Une page à deux colonnes : fiche d'un film, profil.
    static let page: CGFloat = 1000
    /// Les boutons du bas de l'écran. Au-delà, un bouton devient une bande.
    static let actions: CGFloat = 480
    /// L'affiche d'une rangée qui défile : 104 points sur iPhone.
    static let rail: CGFloat = 148
    /// La plus petite affiche d'une grille. Donne 4 colonnes sur un iPad mini
    /// debout, 6 sur un 13 pouces debout, 8 couché.
    static let gridPoster: CGFloat = 146
    /// Le texte grandit un peu : l'iPad se tient plus loin que le téléphone.
    static let type: CGFloat = 1.12
}

extension View {
    /// Tient le contenu dans une colonne centrée quand la fenêtre est large.
    /// Ne fait rien sur iPhone.
    func wideColumn(_ maxWidth: CGFloat = Wide.reading, alignment: Alignment = .leading) -> some View {
        modifier(WideColumn(maxWidth: maxWidth, alignment: alignment))
    }
}

private struct WideColumn: ViewModifier {
    let maxWidth: CGFloat
    let alignment: Alignment
    @Environment(\.horizontalSizeClass) private var widthClass

    // Deux cadres aux bornes optionnelles, pas un `if` : redimensionner la
    // fenêtre ne doit pas recréer la vue, ni perdre ce qui y est saisi.
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: widthClass.isWide ? maxWidth : nil, alignment: alignment)
            .frame(maxWidth: widthClass.isWide ? .infinity : nil)
    }
}

extension URL {
    /// L'image de fond d'une fiche, dans la taille que sa largeur demande :
    /// `w780` sur iPhone, `w1280` quand elle traverse un iPad.
    func backdrop(isWide: Bool) -> URL {
        guard isWide else { return self }
        return URL(string: absoluteString.replacingOccurrences(of: "/w780/", with: "/w1280/")) ?? self
    }
}

extension GridItem {
    /// Les colonnes d'une grille d'affiches : le compte exact de l'iPhone, ou
    /// autant que la largeur en porte sur iPad.
    static func posters(
        _ widthClass: UserInterfaceSizeClass?,
        count: Int = 3,
        minimum: CGFloat = Wide.gridPoster,
        spacing: CGFloat = Metrics.gutter,
        alignment: Alignment? = nil
    ) -> [GridItem] {
        widthClass.isWide
            ? [GridItem(.adaptive(minimum: minimum), spacing: spacing + 4, alignment: alignment)]
            : Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: alignment), count: count)
    }
}

/// Deux blocs l'un sous l'autre sur iPhone, côte à côte dès que la place le
/// permet : le premier passe alors à droite, dans une colonne étroite.
///
/// Un `Layout`, et non deux branches : la mise en page suit la largeur réelle,
/// et tourner l'iPad ne recharge rien.
struct SideBySide: Layout {
    /// La largeur à partir de laquelle les deux blocs se placent côte à côte.
    var threshold: CGFloat = 640
    /// La part de la colonne étroite.
    var asideShare: CGFloat = 0.38
    var asideOnTrailing = true
    /// L'espace entre les deux blocs, dans un sens puis dans l'autre.
    var stackSpacing: CGFloat = 0
    var columnSpacing: CGFloat = 0
    var isEnabled = true

    private func splits(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        isEnabled && subviews.count == 2 && width.isFinite && width >= threshold
    }

    private func widths(_ total: CGFloat) -> (aside: CGFloat, main: CGFloat) {
        let aside = ((total - columnSpacing) * asideShare).rounded()
        return (aside, total - columnSpacing - aside)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        if splits(width, subviews) {
            let columns = widths(width)
            let aside = subviews[0].sizeThatFits(ProposedViewSize(width: columns.aside, height: nil))
            let main = subviews[1].sizeThatFits(ProposedViewSize(width: columns.main, height: nil))
            return CGSize(width: width, height: max(aside.height, main.height))
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + stackSpacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if splits(bounds.width, subviews) {
            let columns = widths(bounds.width)
            let asideX = asideOnTrailing ? bounds.minX + columns.main + columnSpacing : bounds.minX
            let mainX = asideOnTrailing ? bounds.minX : bounds.minX + columns.aside + columnSpacing
            subviews[0].place(at: CGPoint(x: asideX, y: bounds.minY), proposal: ProposedViewSize(width: columns.aside, height: nil))
            subviews[1].place(at: CGPoint(x: mainX, y: bounds.minY), proposal: ProposedViewSize(width: columns.main, height: nil))
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let slot = ProposedViewSize(width: bounds.width, height: nil)
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: slot)
            y += subview.sizeThatFits(slot).height + stackSpacing
        }
    }
}
