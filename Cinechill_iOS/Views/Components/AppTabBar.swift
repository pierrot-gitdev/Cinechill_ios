//
//  AppTabBar.swift
//  Cinechill_iOS
//

import SwiftUI

/// La barre d'onglets : une barre de verre qui flotte, et la lampe posée dessus.
///
/// Depuis le 24 décembre 2026 elle remplace « Le Seuil », pleine largeur et
/// opaque. La forme est celle des barres d'iOS : une capsule translucide, posée
/// par-dessus l'écran, sous laquelle les affiches continuent de défiler. Ce qui
/// reste de Cinechill est la lumière : une lampe sur l'arête haute du verre, et
/// son faisceau qui descend sur l'onglet ouvert.
///
/// Trois décisions structurent le dessin :
/// - **Rien ne bouge en dehors de la lumière.** Les icônes ne grossissent pas,
///   ne se déplacent pas, ne changent pas de forme : elles s'éclairent.
/// - **Les cinq noms sont toujours écrits**, comme sur les barres d'iOS.
/// - **Le doigt peut glisser** d'un onglet à l'autre : la lampe le suit, et
///   l'onglet s'ouvre au lâcher.
///
/// Quand on descend dans une page, elle se replie à gauche sur l'onglet ouvert
/// (`TabBarFold`). Un appui la rouvre, sans changer d'onglet ni bouger la page.
///
/// Elle recouvre le contenu : `TabRoots` réserve sa place dans la zone sûre de
/// chaque onglet (`clearance`), pour que rien ne reste caché dessous.
struct AppTabBar: View {
    let selectedTab: Int
    /// Appelé à chaque appui, y compris sur l'onglet déjà ouvert : il ramène
    /// alors à son écran principal.
    let onSelect: (Int) -> Void
    var isFolded = false
    var onUnfold: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// L'abscisse du doigt qui glisse sur la barre. `GestureState` : un geste
    /// interrompu par le système rend la lampe à l'onglet ouvert.
    @GestureState private var dragX: CGFloat?

    // MARK: Les mesures

    fileprivate static let height: CGFloat = 62
    fileprivate static let foldedHeight: CGFloat = 52
    private static let sideMargin: CGFloat = 21
    private static let maxWidth: CGFloat = 420
    /// L'air entre le bout de la capsule et le premier onglet.
    private static let inset: CGFloat = 4
    fileprivate static let iconSize: CGFloat = 24
    fileprivate static let labelSize: CGFloat = 10
    /// La capsule repliée : la largeur du nom et ses marges, 64 pt au moins.
    private static let foldedPadding: CGFloat = 28
    private static let foldedMinWidth: CGFloat = 64

    /// L'écart entre la barre et le bas physique de l'écran. Au-dessus du trait
    /// d'accueil, celui des barres d'iOS ; sans trait (iPhone SE), plus serré :
    /// la hauteur y est comptée.
    private static func bottomGap(safeArea: CGFloat) -> CGFloat {
        safeArea > 0 ? 21 : 8
    }

    /// Ce que la barre prend au-dessus de la zone sûre du bas. Avec le trait
    /// d'accueil (34 pt), 49 pt : exactement la hauteur de l'ancienne barre,
    /// donc aucun écran ne perd de place.
    static func clearance(safeArea: CGFloat) -> CGFloat {
        max(0, height + bottomGap(safeArea: safeArea) - safeArea)
    }

    /// De combien descendre la barre, calée sur le bas de la zone sûre.
    static func drop(safeArea: CGFloat) -> CGFloat {
        safeArea - bottomGap(safeArea: safeArea)
    }

    /// **Calculée, jamais `static let`.** Une propriété statique n'est initialisée
    /// qu'une fois par processus : les libellés y étaient résolus au premier accès
    /// et n'en bougeaient plus. Changer de langue reconstruit bien la hiérarchie
    /// de vues (`.id(language.selection)` à la racine), mais la mémoire d'un
    /// `static` survit à cette reconstruction — la barre restait donc dans la
    /// langue du tout premier affichage.
    private var items: [(icon: CinechillIcon, label: String)] {
        [
            (.accueil, String(localized: "Accueil", bundle: .app)),
            (.cinematch, String(localized: "CinéMatch", bundle: .app)),
            (.decouvrir, String(localized: "Découvrir", bundle: .app)),
            (.galerie, String(localized: "Galerie", bundle: .app)),
            (.watchlist, String(localized: "Watchlist", bundle: .app))
        ]
    }

    /// Lente au départ, longue à l'arrivée : une lumière qui se déplace trop
    /// vite scintille au lieu de couler. 0,28 s, car on change d'onglet des
    /// dizaines de fois par soirée.
    private static let travel = Animation.timingCurve(0.22, 1, 0.32, 1, duration: 0.28)
    /// Sous le doigt : assez court pour ne pas traîner, assez long pour que la
    /// lampe rejoigne le doigt au lieu d'y sauter.
    private static let follow = Animation.interactiveSpring(response: 0.16, dampingFraction: 1)

    /// Le repli et son retour.
    private static let fold = Animation.timingCurve(0.22, 1, 0.32, 1, duration: 0.32)

    var body: some View {
        GeometryReader { proxy in
            let row = TabRow(
                width: proxy.size.width, count: items.count, inset: Self.inset, foldedWidth: foldedWidth
            )

            ZStack(alignment: .bottomLeading) {
                Color.clear
                TabBarStage(
                    items: items, row: row, selectedTab: selectedTab,
                    lit: dragX.map(row.index(at:)) ?? selectedTab, isFolded: isFolded,
                    progress: isFolded ? 1 : 0, lampTab: dragX.map(row.position(of:)) ?? CGFloat(selectedTab)
                ) { tab in
                    if isFolded { onUnfold() } else { onSelect(tab) }
                }
                // La lampe saute d'onglet en onglet quand le mouvement est réduit.
                .animation(reduceMotion ? nil : (dragX == nil ? Self.travel : Self.follow), value: dragX.map(row.position(of:)) ?? CGFloat(selectedTab))
                .animation(reduceMotion ? nil : Self.fold, value: isFolded)
                // Prioritaire sur les boutons : dès que le doigt glisse, l'appui
                // en cours est annulé, et un seul des deux ouvre un onglet.
                .highPriorityGesture(slide(in: row), including: isFolded ? .subviews : .all)
                // Mouvement réduit : une barre s'efface, l'autre apparaît.
                .id(reduceMotion && isFolded)
                .transition(.opacity)
            }
            .animation(reduceMotion ? .linear(duration: 0.2) : nil, value: isFolded)
        }
        .frame(height: Self.height)
        .frame(maxWidth: Self.maxWidth)
        .padding(.horizontal, Self.sideMargin)
    }

    private var foldedWidth: CGFloat {
        let font = UIFont.systemFont(ofSize: Self.labelSize, weight: .semibold)
        let label = (items[selectedTab].label as NSString).size(withAttributes: [.font: font]).width
        return max(Self.foldedMinWidth, label.rounded(.up) + Self.foldedPadding)
    }

    private func slide(in row: TabRow) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($dragX) { value, x, _ in x = value.location.x }
            .onEnded { value in
                let tab = row.index(at: value.location.x)
                // Revenu à son point de départ : on a renoncé.
                if tab != selectedTab { onSelect(tab) }
            }
    }

}

/// La barre dessinée pour un avancement donné : 0 entière, 1 repliée. Elle se
/// redessine à chaque image du repli, pour que chaque onglet s'efface avant que
/// le bord de la capsule ne le coupe.
private struct TabBarStage: View, Animatable {
    let items: [(icon: CinechillIcon, label: String)]
    let row: TabRow
    let selectedTab: Int
    let lit: Int
    let isFolded: Bool
    var progress: CGFloat
    /// La lampe, comptée en onglets : 0 au milieu du premier, 4 au milieu du dernier.
    var lampTab: CGFloat
    let onTap: (Int) -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, lampTab) }
        set {
            progress = newValue.first
            lampTab = newValue.second
        }
    }

    var body: some View {
        let lampX = row.lampX(at: lampTab, progress: progress)

        ZStack(alignment: .topLeading) {
            glass
            beam(at: lampX)
            litRim(at: lampX)
            lampFilament(at: lampX)
            tabRow
        }
        .frame(
            width: row.capsuleWidth(progress),
            height: AppTabBar.height + (AppTabBar.foldedHeight - AppTabBar.height) * progress,
            alignment: .topLeading
        )
        .contentShape(Capsule())
    }

    // MARK: Le verre

    /// Le verre d'iOS à partir d'iOS 26, un matériau translucide avant. Le voile
    /// de nuit tient les icônes lisibles sur une affiche claire : sans lui, le
    /// verre s'éclaircit avec ce qui passe dessous.
    @ViewBuilder
    private var glass: some View {
        if reduceTransparency {
            Capsule()
                .fill(Ink.ground3)
                .overlay { rim }
        } else if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(.regular, in: .capsule)
                .overlay { Capsule().fill(Ink.ground.opacity(0.42)) }
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay { Capsule().fill(Ink.ground.opacity(0.46)) }
                .overlay { rim }
                .shadow(color: .black.opacity(0.4), radius: 16, y: 10)
        }
    }

    /// L'arête du verre, quand le système ne la dessine pas.
    private var rim: some View {
        Capsule()
            .strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: CinechillPalette.rimMid.opacity(0.36), location: 0),
                        .init(color: CinechillPalette.rimMid.opacity(0.10), location: 0.45),
                        .init(color: CinechillPalette.rimMid.opacity(0.18), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                ),
                lineWidth: 1
            )
    }

    // MARK: La lumière

    /// Le faisceau : un cône flou qui s'ouvre vers le bas, dans une nappe plus
    /// large. Les bouts de la capsule le coupent, il reste dans le verre.
    private func beam(at x: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [light.opacity(0.34), light.opacity(0.09), .clear],
                        center: .center, startRadius: 0, endRadius: 62
                    )
                )
                .frame(width: 124, height: 124)
                .position(x: x, y: 0)

            BeamCone()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: lamp.opacity(0.55), location: 0),
                            .init(color: light.opacity(0.20), location: 0.6),
                            .init(color: light.opacity(0.04), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 80, height: 76)
                .blur(radius: 5)
                .position(x: x, y: 32)
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// L'arête du verre s'éclaire autour de la lampe.
    private func litRim(at x: CGFloat) -> some View {
        Ellipse()
            .fill(
                RadialGradient(
                    colors: [lamp.opacity(0.9), light.opacity(0.3), .clear],
                    center: .center, startRadius: 0, endRadius: 58
                )
            )
            .frame(width: 116, height: 116)
            .position(x: x, y: 0)
            .mask { Capsule().strokeBorder(lineWidth: 1) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func lampFilament(at x: CGFloat) -> some View {
        Capsule()
            .fill(lamp)
            .frame(width: 26, height: 2.5)
            .shadow(color: light.opacity(0.85), radius: 4, y: 1)
            .shadow(color: light.opacity(0.45), radius: 10, y: 2)
            .position(x: x, y: 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Les onglets

    private var tabRow: some View {
        ZStack(alignment: .topLeading) {
            ForEach(items.indices, id: \.self) { index in
                let isOpen = index == selectedTab
                tabButton(index, isLit: lit == index)
                    .frame(width: row.step)
                    .opacity(isOpen ? 1 : row.opacity(of: index, progress: progress))
                    .offset(x: row.tabX(index, isOpen: isOpen, progress: progress))
                    .allowsHitTesting(isOpen || !isFolded)
                    .accessibilityHidden(!isOpen && isFolded)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func tabButton(_ index: Int, isLit: Bool) -> some View {
        let item = items[index]

        return Button {
            onTap(index)
        } label: {
            VStack(spacing: 3) {
                CinechillNavIcon(item.icon)
                    .frame(width: AppTabBar.iconSize, height: AppTabBar.iconSize)

                Text(item.label)
                    .font(.system(size: AppTabBar.labelSize, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TabLightStyle(isLit: isLit))
        .accessibilityLabel(
            isFolded ? String(localized: "\(item.label), afficher tous les onglets", bundle: .app) : item.label
        )
        .accessibilityAddTraits(selectedTab == index ? [.isSelected] : [])
        // Les libellés restent à 10 pt, comme ceux des barres d'Apple : la
        // loupe du « texte plus grand » les montre à l'appui long.
        .accessibilityShowsLargeContentViewer {
            CinechillNavIcon(item.icon)
            Text(item.label)
        }
    }

    // MARK: Palette

    // L'app est verrouillée en sombre (voir `Cinechill_iOSApp`) : une seule
    // palette suffit ici.
    private let light = CinechillPalette.light
    private let lamp = CinechillPalette.lightPale
}

/// L'appui éclaire l'icône dès que le doigt se pose. Rien ne rétrécit : dans
/// la barre, seule la lumière bouge.
private struct TabLightStyle: ButtonStyle {
    let isLit: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isOn = isLit || configuration.isPressed
        configuration.label
            .foregroundStyle(isOn ? CinechillPalette.rimHigh : Color(hex: 0xE8EFF8).opacity(0.86))
            .animation(.easeOut(duration: 0.18), value: isOn)
    }
}

/// Où tombent les onglets dans la largeur de la barre, entière ou repliée.
private struct TabRow {
    let width: CGFloat
    let count: Int
    let inset: CGFloat
    let foldedWidth: CGFloat

    var step: CGFloat { max(0, (width - 2 * inset) / CGFloat(count)) }

    func index(at x: CGFloat) -> Int {
        guard step > 0 else { return 0 }
        return min(count - 1, max(0, Int((x - inset) / step)))
    }

    /// L'abscisse du doigt, comptée en onglets. La lampe ne sort pas des deux
    /// onglets d'extrémité.
    func position(of x: CGFloat) -> CGFloat {
        guard step > 0 else { return 0 }
        return min(CGFloat(count - 1), max(0, (x - inset) / step - 0.5))
    }

    // MARK: Le repli, de 0 (entière) à 1 (repliée)

    func capsuleWidth(_ progress: CGFloat) -> CGFloat {
        width + (foldedWidth - width) * progress
    }

    func lampX(at tab: CGFloat, progress: CGFloat) -> CGFloat {
        let x = inset + step * (tab + 0.5)
        return x + (foldedWidth / 2 - x) * progress
    }

    func tabX(_ index: Int, isOpen: Bool, progress: CGFloat) -> CGFloat {
        let x = inset + step * CGFloat(index)
        return isOpen ? x + ((foldedWidth - step) / 2 - x) * progress : x
    }

    /// Un onglet fermé s'efface tôt, et toujours avant le bord de la capsule.
    func opacity(of index: Int, progress: CGFloat) -> CGFloat {
        func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
        let end = inset + step * CGFloat(index + 1)
        return unit(1 - progress * 2.6) * unit((capsuleWidth(progress) + 14 - end) / 14)
    }
}

/// Le faisceau d'une lampe de poche : étroit sous la lampe, large en bas.
private struct BeamCone: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - rect.width * 0.16, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.16, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// La nuit qui monte derrière la barre : ce qui défile s'éteint en approchant
/// du bas de l'écran, et la barre s'en détache.
struct TabBarFade: View {
    var body: some View {
        LinearGradient(
            colors: [Ink.ground.opacity(0), Ink.ground.opacity(0.62)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 96)
        .ignoresSafeArea(.container, edges: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Barre de verre") {
    @Previewable @State var tab = 0
    @Previewable @State var isFolded = false

    ZStack(alignment: .bottom) {
        PlanGround().ignoresSafeArea()
        Button("Replier") { isFolded.toggle() }.frame(maxHeight: .infinity)
        AppTabBar(selectedTab: tab, onSelect: { tab = $0 }, isFolded: isFolded, onUnfold: { isFolded = false })
    }
}
