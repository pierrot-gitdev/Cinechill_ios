//
//  CinechillDesign.swift
//  Cinechill_iOS
//

import SwiftUI

// MARK: - Les encres

/// Les neuf valeurs de l'application — direction « Le Plan », sur la nuit
/// bleue « Faisceau » (décembre 2026).
///
/// Trois nuits, un papier, trois encres, deux signaux. En régime courant un
/// écran n'en emploie que quatre : l'accent et l'écart ne servent qu'à dire
/// quelque chose. Toutes sont à plat. La seule lueur de l'app est celle du
/// fond des écrans, `PlanGround`.
///
/// Les encres ont quitté le beige pour un gris bleuté en gardant leur clarté :
/// la nuit a changé de teinte, pas de valeur.
///
/// **L'ordre de clarté est la règle du jeu**, et il est univoque : papier 96,
/// encre 86,8, lumière 85,3, encre 2 74,5, écart 72,9, encre 3 60,6 (L\* CIE).
/// L'objet le plus clair d'un écran est donc toujours son action principale.
/// Ce n'était pas le cas : l'ancienne encre de texte (#EDF1F5, L\* 95) était
/// *plus claire* que l'accent (L\* 85,3), si bien que le cyan ne pouvait pas
/// sortir du texte au milieu duquel il était posé. Une singleton de couleur ne
/// capture l'attention que si elle est plus saillante que le reste (Theeuwes
/// 1992), et le contraste de teinte ne compense pas un déficit de luminance
/// (Buchner & Baumgartner 2007).
///
/// Ces valeurs ont d'abord vécu dans `AuthComponents` sous le nom `AuthInk`,
/// parce que l'authentification est le premier écran à avoir été dessiné dans
/// cette direction. Elles n'ont jamais été propres à l'authentification :
/// `AuthInk` n'est plus qu'un renvoi vers ce jeu-ci.
enum Ink {
    /// La nuit à plat. Le fond d'un écran entier se peint avec `PlanGround`,
    /// qui finit sur cette couleur.
    static let ground = CinechillPalette.night          // #050A16
    /// Ce qui est posé sur le fond. Voir `CinechillPalette.nightRaised`.
    static let ground2 = CinechillPalette.nightRaised   // #0B1323
    /// Le seul niveau flottant. Voir `CinechillPalette.nightFloat`.
    static let ground3 = CinechillPalette.nightFloat    // #111B31

    /// **Le seul aplat clair de l'interface, et donc l'action principale.**
    /// Rien d'autre ne le porte : une sélection se dit à l'encre, un cran plus
    /// bas, pour que la hiérarchie tienne sans qu'on l'explique.
    static let paper = Color(hex: 0xF1F4F9)

    static let ink = Color(hex: 0xD3DAE5)
    static let ink2 = Color(hex: 0xAEB8C9)
    /// **Jamais de texte sous 13 pt.** Compteurs, états désactivés, glyphes.
    ///
    /// L'ancienne valeur (#59636E) affichait 3,14:1 sur le fond, sous le seuil
    /// AA, et servait pourtant à 11 et 12 pt : c'est exactement le cas que
    /// Zlokazova & Burmistrov (2017, N = 63) isolent comme le pire, faible
    /// contraste *en polarité négative*, où les scores de lisibilité
    /// s'effondrent plus de trois fois plus vite que sur fond clair. Celle-ci
    /// tient 6,4:1 sur la nuit, 4,9:1 au plus fort de la lueur. Ce qui portait
    /// une note de section passe à `ink2`.
    static let ink3 = Color(hex: 0x8593AB)

    /// Les filets restent translucides : un plafond de bloc se pose parfois sur
    /// une affiche, dont on ne connaît pas la valeur.
    static let rule = Color(hex: 0xD6E0F0).opacity(0.14)
    static let ruleSet = Color(hex: 0xD6E0F0).opacity(0.28)

    /// Le point de lumière de la famille d'icônes. **Deux occurrences par écran
    /// au maximum**, et jamais autrement que sous la forme d'un carré de 5 pt.
    /// Un sens unique dans toute l'app : *acquis, vérifié, non lu*.
    ///
    /// Gardé à saturation pleine : c'est la saturation qui porte l'effet
    /// d'activation (Wilms & Oberfeld 2018, η²p = .693), et la teinte n'agit
    /// qu'aux saturations élevées. Material conseille de désaturer les accents
    /// en mode sombre ; ce conseil vise le texte coloré en petit corps, pas une
    /// pastille, et on ne le suit pas.
    static let light = CinechillPalette.light           // #7FE3FF
    /// L'écart. Remonté de 68 à 84 % de saturation : sur un fond bleu, une
    /// teinte chaude était un événement par sa seule présence ; sur une nuit
    /// chaude à 14 %, il lui faut de la chroma pour rester un événement.
    static let warn = Color(hex: 0xF2A06A)
}

// MARK: - Les mesures

/// Les mesures communes à toutes les planches. Elles ne dépendent d'aucun
/// contenu : c'est cette constance — pas un effet — qui fait qu'on reconnaît
/// l'application d'un écran à l'autre.
enum Metrics {
    /// Marge d'écran. Une seule, partout.
    static let margin: CGFloat = 24
    /// Gouttière entre deux objets d'une même rangée.
    static let gutter: CGFloat = 10

    /// **Le seul rayon de l'application.** Les avatars sont des cercles, tout le
    /// reste — contrôles, affiches, logos, vignettes — passe par cette valeur.
    static let radius: CGFloat = 3

    static let field: CGFloat = 32
    static let button: CGFloat = 52
    static let buttonSecondary: CGFloat = 48
    /// La hauteur d'un contrôle posé dans le contenu (barre de décision, chips
    /// pleine largeur) : plus bas qu'une action de plancher d'authentification.
    static let control: CGFloat = 44

    /// Une transition de valeur, pas une animation : rien ne se déplace.
    static let shift = Animation.easeOut(duration: 0.18)
    /// Le dépliage d'un bloc — seul mouvement de mise en page autorisé.
    static let unfold = Animation.easeOut(duration: 0.2)
}

// MARK: - Le point

/// Le seul aplat d'accent de l'interface, à la taille de la famille d'icônes.
///
/// Il ne dit qu'une chose, partout : **c'est acquis**. Un pseudo libre à
/// l'inscription, une plateforme retenue dans les réglages, un film déjà vu sur
/// une affiche, une notification non lue. Un signe, un sens.
struct PlanLight: View {
    var tint: Color = Ink.light

    var body: some View {
        Rectangle()
            .fill(tint)
            .frame(width: 5, height: 5)
            .transition(.opacity)
    }
}

/// Le même point, creux. Il dit « prévu » là où le point plein dit « acquis » :
/// c'est le remplissage, et non la teinte, qui porte la différence — l'écran
/// reste donc lisible en niveaux de gris.
struct PlanLightOutline: View {
    var tint: Color = Ink.light

    var body: some View {
        Rectangle()
            .strokeBorder(tint, lineWidth: 1)
            .frame(width: 6, height: 6)
            .transition(.opacity)
    }
}

// MARK: - Le filet

/// Le plafond, le plancher, la clôture d'un bloc. Un point, à plat.
struct PlanEdge: View {
    var tint: Color = Ink.rule

    var body: some View {
        Rectangle()
            .fill(tint)
            .frame(height: 1)
    }
}

/// Le voile sous les actions d'une fiche. Le contenu s'éteint juste au-dessus
/// d'elles et continue de défiler derrière, jusque sous la barre d'onglets.
struct PlanFloorVeil: View {
    /// Ce que le fondu prend au-dessus du plancher.
    private static let rise: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [Ink.ground.opacity(0), Ink.ground.opacity(0.96)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: Self.rise)
            Ink.ground.opacity(0.96)
        }
        .padding(.top, -Self.rise)
        .ignoresSafeArea(.container, edges: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Le filet qui s'évanouit à ses extrémités, celui de `AppHeaderView`. Il sépare sans jamais fermer, et c'est son égalité d'un écran à
/// l'autre qui fait lire l'application comme un seul volume.
struct PlanRail: View {
    var tint: Color = Ink.ink.opacity(0.22)

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: tint, location: 0.12),
                .init(color: tint, location: 0.88),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading, endPoint: .trailing
        )
        .frame(height: 1)
    }
}

// MARK: - Le voile

/// Ce qui remplace `ultraThinMaterial` sous un en-tête épinglé.
///
/// Un matériau translucide emprunte l'esthétique du système d'exploitation —
/// c'est exactement ce que la direction cherche à ne pas faire. Le voile obtient
/// la même lisibilité avec la nuit de la marque, et s'éteint avant son filet :
/// c'est lui, et non un bord de matériau, qui marque la limite.
struct PlanScrim: View {
    var body: some View {
        // La lueur elle-même, et non la nuit à plat : posé en haut de l'écran,
        // là où la lueur est la plus forte, un voile uni ferait une bande
        // sombre sous le plafond.
        PlanGround()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.62),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
    }
}

// MARK: - Le fond

/// La nuit des écrans CinéMatch : le bleu nuit `#1A1F2C`, celui du mur du
/// salon.
///
/// CinéMatch se regarde comme une soirée film dans le noir. Le salon de
/// l'accueil peint ce mur puis l'assombrit en s'éloignant de la télé, seule
/// lumière de la pièce (voir `SalonPainter.paint`). Les autres écrans du
/// parcours reprennent la même nuit, avec la lueur de l'écran venue du haut.
/// Seuls les écrans du parcours CinéMatch s'en servent.
enum CineMatchInk {
    static let ground = Color(hex: 0x1A1F2C)
    static let ground2 = Color(hex: 0x222837)
    static let ground3 = Color(hex: 0x2A3142)
    static let beamCore = Color(hex: 0x222A3B)
    static let beamMid = Color(hex: 0x1D2331)
}

/// Le fond d'un écran : la nuit bleue, éclairée par le haut comme une salle
/// pendant la projection.
///
/// La lueur part du haut de l'écran et s'éteint sur `Ink.ground` à 520 pt.
/// Elle est **ancrée à l'écran, pas à la vue** : son centre se calcule depuis
/// la position de la vue dans la fenêtre. Une barre collante, un plafond ou
/// une ligne de liste peints avec `PlanGround` reprennent donc exactement la
/// valeur du fond derrière eux, et ne font pas de bande. Le bas de l'écran,
/// derrière la barre d'onglets et les planchers de décision, tombe sur la nuit à plat :
/// `Ink.ground` y reste juste.
///
/// Pour un fond d'écran entier : `PlanGround().ignoresSafeArea()`.
/// Les écrans CinéMatch passent `tone: .cineMatch` (voir `CineMatchInk`).
struct PlanGround: View {
    /// Au-delà, la nuit à plat.
    static let reach: CGFloat = 520

    enum Tone {
        /// La nuit bleue de l'application.
        case app
        /// La nuit presque noire de CinéMatch.
        case cineMatch
    }

    var tone: Tone = .app

    private var stops: [Gradient.Stop] {
        switch tone {
        case .app:
            [
                .init(color: CinechillPalette.beamCore, location: 0),
                .init(color: CinechillPalette.beamMid, location: 0.52),
                .init(color: Ink.ground, location: 1)
            ]
        case .cineMatch:
            [
                .init(color: CineMatchInk.beamCore, location: 0),
                .init(color: CineMatchInk.beamMid, location: 0.52),
                .init(color: CineMatchInk.ground, location: 1)
            ]
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            RadialGradient(
                stops: stops,
                // Le haut de l'écran, ramené dans le repère de la vue. Les
                // vues qui le portent sont centrées, d'où le milieu en largeur.
                center: UnitPoint(
                    x: 0.5,
                    y: frame.height > 0 ? -frame.minY / frame.height : 0
                ),
                startRadius: 0,
                endRadius: Self.reach
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Typographie

/// Une taille de texte qui suit le réglage « Taille du texte » de l'iPhone.
///
/// Les tailles du dessin restent celles d'origine à la taille par défaut :
/// `@ScaledMetric` rend exactement la valeur de base tant que le réglage n'a
/// pas bougé. Au-delà, le texte grandit sur la courbe du style système le plus
/// proche (une note de 12 pt grandit comme `.caption`, un titre de 22 pt comme
/// `.title2`), si bien que petits et grands textes gardent leur rapport.
///
/// Tout `.system(size:)` de l'app passe par ici, sauf ce qui est dessiné et non
/// lu : le logo, l'ouverture, l'écu, la barre d'onglets (qui a sa loupe).
private struct PlanScaledFont: ViewModifier {
    @ScaledMetric private var scaled: CGFloat
    @Environment(\.horizontalSizeClass) private var widthClass
    private var size: CGFloat { widthClass.isWide ? scaled * Wide.type : scaled }
    private let weight: Font.Weight
    private let design: Font.Design
    /// Interlettrage en fraction de la taille, pour qu'il grandisse avec elle.
    private let kerningRatio: CGFloat?

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, kerningRatio: CGFloat?) {
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: Self.style(for: size))
        self.weight = weight
        self.design = design
        self.kerningRatio = kerningRatio
    }

    /// L'interlettrage n'est posé que s'il est demandé : un `kerning(0)` d'office
    /// écraserait celui qu'un appelant ajoute par-dessus.
    @ViewBuilder
    func body(content: Content) -> some View {
        // `.font(.system(size:))` ici et nulle part ailleurs : c'est la seule
        // ligne qui pose la police. Écrire `planFont` à sa place ferait
        // s'appeler le modificateur lui-même, sans fin.
        if let kerningRatio {
            content
                .font(.system(size: size, weight: weight, design: design))
                .kerning(size * kerningRatio)
        } else {
            content.font(.system(size: size, weight: weight, design: design))
        }
    }

    /// Le style système dont la courbe de croissance est la plus proche.
    static func style(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<16: .subheadline
        case ..<18.5: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        default: .largeTitle
        }
    }
}

extension View {
    /// Une planche posée au centre de l'écran, qui défile seulement si elle ne
    /// tient plus en hauteur : texte agrandi sur un iPhone SE. Tant qu'elle
    /// tient, rien ne change, pas même le rebond d'un défilement inutile.
    func planScrollsIfNeeded() -> some View {
        ViewThatFits(in: .vertical) {
            self
            ScrollView { self }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
        }
    }

    /// La police système de l'app, à une taille qui suit Dynamic Type.
    func planFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(PlanScaledFont(size: size, weight: weight, design: design, kerningRatio: nil))
    }

    /// Le niveau de service : libellés de section, actions secondaires, unités.
    /// Interlettré parce que des capitales serrées ne se lisent pas, semi-gras
    /// parce qu'à 10 pt une graisse fine disparaît.
    func planLabel() -> some View {
        self.planFont(10, weight: .semibold)
            .tracking(1.8)
            .textCase(.uppercase)
    }

    /// Un titre de planche. La graisse et l'interlettrage sont ceux de
    /// l'authentification — c'est la seule échelle de titre de l'application.
    func planTitle(_ size: CGFloat = 22) -> some View {
        // −0,028 em, la valeur du parcours d'authentification, qui suit la
        // taille réelle quand le texte grandit.
        modifier(PlanScaledFont(size: size, weight: .light, design: .default, kerningRatio: -0.028))
    }
}

/// Le libellé d'une section, avec sa note de service optionnelle.
///
/// La note dit la **conséquence**, jamais le mécanisme : « ce qui n'est pas chez
/// toi ne te sera pas proposé » plutôt que la liste des écrans qui consomment
/// le réglage.
///
/// Elle est en `ink2` et non en `ink3` : à 12 pt, l'encre la plus basse tombe
/// sous le seuil de lisibilité que la littérature mesure en polarité négative.
struct PlanSectionLabel: View {
    let title: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .planLabel()
                .foregroundStyle(Ink.ink2)

            if let note, !note.isEmpty {
                Text(note)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Les actions

/// L'action principale : le seul aplat clair de l'écran, et donc le seul objet
/// sur lequel l'œil n'hésite pas.
///
/// Le chargement se joue dans le bouton — un filet de 2 pt parcourt son bord
/// bas. Pas de voile, pas de roue posée ailleurs, et le libellé dit ce qui se
/// passe plutôt que de disparaître.
struct PlanButton: View {
    let title: String
    var loadingTitle: String?
    var isLoading: Bool = false
    var isEnabled: Bool = true
    /// Hauteur du bouton. Le plancher d'authentification est plus haut qu'une
    /// action posée dans le contenu.
    var height: CGFloat = Metrics.button
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travel: CGFloat = -1

    var body: some View {
        Button(action: action) {
            Text(isLoading ? (loadingTitle ?? title) : title)
                .planFont(15.5, weight: .semibold)
                .kerning(-0.08)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(Ink.ground)
                .frame(maxWidth: .infinity)
                .frame(minHeight: height)
                .background(Ink.paper)
                .overlay(alignment: .bottomLeading) { progress }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                // Désactivé se lit plus pâle qu'en attente : à 0,6 comme le
                // chargement, un bouton pas encore utilisable paraissait prêt.
                .opacity(isLoading ? 0.6 : (isEnabled ? 1 : 0.3))
                .animation(Metrics.shift, value: isEnabled)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .disabled(isLoading || !isEnabled)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isLoading ? [.updatesFrequently] : [])
    }

    @ViewBuilder
    private var progress: some View {
        if isLoading && !reduceMotion {
            GeometryReader { geo in
                Rectangle()
                    .fill(Ink.ground.opacity(0.4))
                    .frame(width: geo.size.width * 0.45, height: 2)
                    .offset(x: travel * geo.size.width)
                    .onAppear {
                        travel = -0.45
                        withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: false)) {
                            travel = 1
                        }
                    }
            }
            .frame(height: 2)
        }
    }
}

/// Une porte tierce, un retour, une action de second rang. Contour, jamais
/// rempli : ce sont des alternatives, pas des concurrentes de l'action
/// principale.
struct PlanSecondaryButton: View {
    let title: String
    var icon: Image?
    var isEnabled: Bool = true
    var height: CGFloat = Metrics.buttonSecondary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon {
                    icon.planFont(15, weight: .medium)
                }
                Text(title)
                    .planFont(14.5, weight: .medium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Ink.ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: height)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .stroke(Ink.ruleSet, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .disabled(!isEnabled)
    }
}

// MARK: - La puce

/// Une puce d'option : contour au repos, aplat d'encre une fois retenue.
///
/// Un seul composant pour tous les sélecteurs de l'app — axe de la galerie,
/// budget de la watchlist, filtre des badges, génération des réglages. Les
/// quatre en avaient chacun un, avec quatre dessins et trois couleurs.
struct PlanChip: View {
    let title: String
    var isOn: Bool
    /// La puce d'exclusion : barrée et à l'écart, la forme dit le retrait avant
    /// la couleur — l'écran reste lisible en niveaux de gris.
    var isExcluded: Bool = false
    var fillsWidth: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .planFont(12.5, weight: isOn ? .semibold : .regular)
                .monospacedDigit()
                .strikethrough(isExcluded, pattern: .solid, color: Ink.warn)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .padding(.horizontal, fillsWidth ? 6 : 12)
                .padding(.vertical, 8)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ink)
                    } else {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .strokeBorder(isExcluded ? Ink.warn.opacity(0.5) : Ink.ruleSet, lineWidth: 1)
                    }
                }
                // La boîte dessinée fait 31 pt, soit 4,9 mm : moitié de l'aire
                // que Parhi et al. (2006) recommandent au pouce, et les 44 pt
                // d'Apple sont eux-mêmes un plancher et non une cible. On ajoute
                // la place qui manque, on la reprend en mise en page, et c'est
                // la forme de frappe qui la garde. Verticalement seulement : sur
                // les quatre côtés, deux puces voisines de la même rangée se
                // disputeraient les taps de l'intervalle.
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .padding(.vertical, -7)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private var foreground: Color {
        if isOn { return Ink.ground }
        return isExcluded ? Ink.warn : Ink.ink2
    }
}

// MARK: - La mesure

/// Une progression, tracée plutôt que remplie.
///
/// Un filet d'un point, la part parcourue à l'encre pleine, et un repère de
/// lumière au front. C'est le même dispositif que le plafond et le plancher :
/// la mesure se lit, elle ne se remplit pas. Remplace partout les jauges en
/// dégradé indigo→rose.
struct PlanProgressRule: View {
    /// Entre 0 et 1.
    let fraction: Double
    var showsMarker: Bool = true
    var tint: Color = Ink.ink

    private var clamped: Double { min(1, max(0, fraction)) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Ink.rule)
                    .frame(height: 1)

                Rectangle()
                    .fill(tint)
                    .frame(width: max(1, proxy.size.width * clamped), height: 1)

                if showsMarker, clamped > 0, clamped < 1 {
                    Rectangle()
                        .fill(Ink.light)
                        .frame(width: 1, height: 5)
                        .offset(x: max(0, proxy.size.width * clamped - 0.5))
                }
            }
            .frame(height: 5)
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

// MARK: - L'état vide

/// L'état vide type : une icône de la famille, ce qui manque, la conséquence,
/// et une sortie. Jamais un encouragement creux.
///
/// Un seul composant pour les six implémentations qui existaient — galerie,
/// watchlist, deck (×2), hall, genre — et qui reposaient toutes sur
/// `.borderedProminent` teinté d'indigo.
struct PlanEmptyState: View {
    var icon: CinechillHallIcon = .salle
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            CinechillHallIconView(icon)
                .frame(width: 34, height: 34)
                .foregroundStyle(Ink.ink3)

            Text(title)
                .planTitle(21)
                .foregroundStyle(Ink.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 22)

            Text(message)
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)

            if let actionTitle, let action {
                PlanButton(title: actionTitle, height: Metrics.control, action: action)
                    .padding(.top, 30)
            }

            if let secondaryTitle, let secondaryAction {
                Button(action: secondaryAction) {
                    Text(secondaryTitle)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink2)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(Ink.ruleSet)
                                .frame(height: 1)
                                .offset(y: 2)
                        }
                        // 44 pt de cible pour un lien de 16 pt de haut.
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - La possession

/// Ce qu'on sait déjà d'un film, posé sur son affiche.
///
/// Point plein : vu. Point creux : en watchlist. C'est le **remplissage**, et
/// non la teinte, qui porte la différence — là où l'app codait les deux mêmes
/// états par un vert et un bleu, appris par convention. L'écran reste lisible en
/// niveaux de gris, et le signe est celui de toute l'application.
struct LibraryMark: View {
    let inGallery: Bool
    let inWatchlist: Bool

    var body: some View {
        Group {
            if inGallery {
                PlanLight()
                    .accessibilityLabel(String(localized: "Déjà vu", bundle: .app))
            } else if inWatchlist {
                PlanLightOutline()
                    .accessibilityLabel(String(localized: "Dans ta watchlist", bundle: .app))
            }
        }
        // Le point est posé sur une affiche, dont on ne connaît pas la valeur :
        // un liseré de nuit le détache quel que soit le fond.
        .shadow(color: Ink.ground.opacity(0.9), radius: 1.5)
    }
}

#Preview("Composants") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                PlanSectionLabel(
                    title: "Mes plateformes",
                    note: "On ne te proposera que des films disponibles sur tes plateformes."
                )

                HStack(spacing: 7) {
                    PlanChip(title: "Action", isOn: false) {}
                    PlanChip(title: "Horreur", isOn: false, isExcluded: true) {}
                    PlanChip(title: "Drame", isOn: true) {}
                }

                // Le chiffre qui domine est ce qui reste, et le cumul passe en
                // second : c'est la forme que prend tout compteur de l'app.
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(verbatim: "36").planTitle(26).foregroundStyle(Ink.ink).monospacedDigit()
                        Text(verbatim: "À TROUVER").planLabel().foregroundStyle(Ink.ink2)
                    }
                    PlanProgressRule(fraction: 0.86)
                    Text(verbatim: "Tu en as déjà 214 sur 250.")
                        .planFont(12)
                        .foregroundStyle(Ink.ink2)
                }

                PlanEdge()

                HStack(spacing: 10) {
                    PlanButton(title: "Vu", height: Metrics.control) {}
                    PlanSecondaryButton(title: "À voir", height: Metrics.control) {}
                }

                PlanEmptyState(
                    icon: .hall,
                    title: "Ta galerie est vide",
                    message: "Les films que tu as vus s'affichent ici. Plus il y en a, mieux on connaît tes goûts.",
                    actionTitle: "Commencer à swiper",
                    action: {}
                )
            }
            .padding(Metrics.margin)
        }
    }
}
