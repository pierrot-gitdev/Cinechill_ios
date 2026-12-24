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
/// Elle recouvre le contenu : `TabRoots` réserve sa place dans la zone sûre de
/// chaque onglet (`clearance`), pour que rien ne reste caché dessous.
struct AppTabBar: View {
    let selectedTab: Int
    /// Appelé à chaque appui, y compris sur l'onglet déjà ouvert : il ramène
    /// alors à son écran principal.
    let onSelect: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// L'abscisse du doigt qui glisse sur la barre. `GestureState` : un geste
    /// interrompu par le système rend la lampe à l'onglet ouvert.
    @GestureState private var dragX: CGFloat?

    // MARK: Les mesures

    private static let height: CGFloat = 62
    private static let sideMargin: CGFloat = 21
    private static let maxWidth: CGFloat = 420
    /// L'air entre le bout de la capsule et le premier onglet.
    private static let inset: CGFloat = 4
    private static let iconSize: CGFloat = 24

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

    var body: some View {
        GeometryReader { proxy in
            let row = TabRow(width: proxy.size.width, count: items.count, inset: Self.inset)
            let lampX = dragX.map(row.clamp) ?? row.center(of: selectedTab)
            let lit = dragX.map(row.index) ?? selectedTab

            ZStack(alignment: .topLeading) {
                glass
                beam(at: lampX)
                litRim(at: lampX)
                lampFilament(at: lampX)
                tabRow(lit: lit, step: row.step)
            }
            // La lampe saute d'onglet en onglet quand le mouvement est réduit.
            .animation(reduceMotion ? nil : (dragX == nil ? Self.travel : Self.follow), value: lampX)
            .contentShape(Capsule())
            // Prioritaire sur les boutons : dès que le doigt glisse, l'appui
            // en cours est annulé, et un seul des deux ouvre un onglet.
            .highPriorityGesture(slide(in: row))
        }
        .frame(height: Self.height)
        .frame(maxWidth: Self.maxWidth)
        .padding(.horizontal, Self.sideMargin)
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

    private func tabRow(lit: Int, step: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                tabButton(index, isLit: lit == index)
                    .frame(width: step)
            }
        }
        .padding(.horizontal, Self.inset)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func tabButton(_ index: Int, isLit: Bool) -> some View {
        let item = items[index]

        return Button {
            onSelect(index)
        } label: {
            VStack(spacing: 3) {
                CinechillNavIcon(item.icon)
                    .frame(width: Self.iconSize, height: Self.iconSize)

                Text(item.label)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TabLightStyle(isLit: isLit))
        .accessibilityLabel(item.label)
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

/// Où tombent les onglets dans la largeur de la barre.
private struct TabRow {
    let width: CGFloat
    let count: Int
    let inset: CGFloat

    var step: CGFloat { max(0, (width - 2 * inset) / CGFloat(count)) }

    func center(of index: Int) -> CGFloat {
        inset + step * (CGFloat(index) + 0.5)
    }

    func index(at x: CGFloat) -> Int {
        guard step > 0 else { return 0 }
        return min(count - 1, max(0, Int((x - inset) / step)))
    }

    /// La lampe ne sort pas des deux onglets d'extrémité.
    func clamp(_ x: CGFloat) -> CGFloat {
        min(center(of: count - 1), max(center(of: 0), x))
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

    ZStack(alignment: .bottom) {
        PlanGround().ignoresSafeArea()
        AppTabBar(selectedTab: tab, onSelect: { tab = $0 })
    }
}
