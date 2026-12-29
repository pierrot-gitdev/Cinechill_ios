//
//  SwipeCardView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le verdict en cours de composition pendant un drag.
enum SwipeVerdict {
    case seen
    case skipped
    case watchlist

    /// Le verdict parle la langue de la fiche film et des grilles : **plein =
    /// vu, creux = à voir, éteint = écarté**. L'écran employait un vert, un bleu
    /// et un gris pour ces trois mêmes états, soit un troisième vocabulaire de
    /// couleur pour la même information.
    var tint: Color {
        switch self {
        case .seen: Ink.light
        case .skipped: Ink.ink3
        case .watchlist: Ink.light
        }
    }

    var isFilled: Bool {
        switch self {
        case .seen: true
        case .skipped, .watchlist: false
        }
    }

    /// Le tampon apparaît du côté d'où vient la carte, comme dans tous les decks
    /// de swipe : c'est le repère que les gens ont déjà.
    var alignment: Alignment {
        switch self {
        case .seen: .topLeading
        case .skipped: .topTrailing
        // La watchlist sort par le haut, et la plaque occupe le bas de la carte :
        // son tampon se pose entre les deux coins hauts, jamais sur le titre.
        case .watchlist: .top
        }
    }
}

/// Où en est la bande-annonce de la carte. Elle ne se cherche qu'au toucher :
/// rien ne se charge pour une vidéo que personne n'a demandée.
enum SwipeTrailerState: Equatable {
    case idle, loading
    /// Le film n'en a pas.
    case missing
    /// La recherche a échoué : un second toucher recommence.
    case failed
}

/// La carte du deck — « la planche ».
///
/// La refonte porte sur une seule décision : **la légende n'est plus posée sur
/// l'affiche, elle est posée à côté**. L'écran empilait un dégradé de 190 pt sur
/// l'image et écrivait par-dessus ; le titre passait donc du blanc franc au gris
/// laiteux selon le film, et une affiche claire le perdait. La plaque est un
/// aplat de nuit, fermée par un filet : la typographie y est toujours à la même
/// valeur, quelle que soit l'affiche.
///
/// Ce que la plaque a permis de gagner ensuite :
/// - **Une hiérarchie éditoriale.** L'année et le genre passent au-dessus du
///   titre, en niveau de service : on lit d'abord de quoi il s'agit, puis quoi.
/// - **La note comme mesure.** Un chiffre seul ne se compare pas ; le filet sous
///   le chiffre place le film sur l'échelle d'un coup d'œil, avec le composant de
///   mesure du reste de l'application.
/// - **Un dépliage au lieu d'un panneau.** Le synopsis fait grandir la plaque
///   vers le haut plutôt que de recouvrir la carte d'un second calque qui
///   redonnait le titre : rien ne se dédouble, et le mouvement dit d'où vient le
///   texte.
struct SwipeCardView: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let card: SwipeCard
    /// Le genre principal, résolu par l'appelant : la carte ne connaît pas le
    /// répertoire des genres.
    var genre: String?
    /// Verdict en cours et son intensité (0 au repos, 1 au seuil de validation).
    var verdict: SwipeVerdict?
    var verdictIntensity: Double = 0
    /// Le seuil est franchi : le verdict est acquis si le doigt se lève.
    var isArmed = false
    /// Le synopsis est ouvert — géré par le deck pour se refermer au swipe.
    var isSynopsisOpen = false
    /// Décalage de l'affiche dans son cadre pendant le geste.
    var parallax: CGSize = .zero
    /// Le doigt est posé sur la carte : on nomme les trois issues.
    var showsCompass = false
    /// La hauteur de la plaque : la colonne des réponses se cale au-dessus,
    /// pour ne pas couvrir le titre.
    var onPlateHeight: ((CGFloat) -> Void)?
    var onTap: () -> Void = {}
    /// Deux taps sur l'affiche : le coup de cœur.
    var onDoubleTap: () -> Void = {}
    /// L'affiche de la carte du dessus, pour une carte du dessous : la sienne
    /// ne se charge qu'après.
    var posterWaitsFor: URL?
    var trailer: SwipeTrailerState = .idle
    var onTrailer: () -> Void = {}
    /// « Voir plus » : le résumé entier, quand la carte le coupe.
    var onReadMore: () -> Void = {}

    /// La hauteur du résumé montré, et celle qu'il ferait en entier.
    @State private var shownOverviewHeight: CGFloat = 0
    @State private var fullOverviewHeight: CGFloat = 0

    private var isOverviewCut: Bool { fullOverviewHeight > shownOverviewHeight + 1 }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
    }


    var body: some View {
        // L'affiche et la plaque se partagent la hauteur au lieu de se
        // superposer : la plaque prend ce que son texte demande, l'affiche
        // occupe tout le reste. C'est cette séparation qui permet de la montrer
        // entière — empilées, il fallait la faire déborder sous la plaque, donc
        // la rogner.
        VStack(spacing: 0) {
            poster
                .contentShape(Rectangle())
                // Le double tap passe en premier : un tap seul n'ouvre le
                // synopsis qu'une fois sûr qu'aucun second ne suit. La plaque,
                // elle, ne connaît que le tap seul et répond sans délai.
                .gesture(
                    TapGesture(count: 2).onEnded(onDoubleTap)
                        .exclusively(before: TapGesture().onEnded(onTap))
                )
            plate
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onPlateHeight?($0) }
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
        }
        .overlay(compass)
        .overlay(shape.strokeBorder(Ink.rule, lineWidth: 1))
        .overlay(verdictBorder)
        .background(Ink.ground)
        .clipShape(shape)
        // Le dépliage s'anime ici, au plus près de ce qui bouge : le déplacement
        // de la carte sous le doigt est appliqué par le deck, au-dessus de cette
        // portée, et reste donc au contact — refermer le synopsis d'un
        // glissement ne fait pas traîner la carte.
        .animation(SwipeMotion.unfold, value: isSynopsisOpen)
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        // Les taps vivent sur l'affiche et la plaque : l'élément combiné doit
        // les reprendre à son compte, sans quoi VoiceOver n'en verrait aucun.
        .accessibilityAction(.default, onTap)
        // Ce qui manque se tait : « tiret » n'est pas une année, ni une note.
        .accessibilityLabel(accessibilityTitle)
        // L'indice ne décrit que l'activation. Il disait les balayages, que
        // VoiceOver ne transmet pas à la carte : les cinq réponses sont dans
        // les actions, que VoiceOver annonce de lui-même.
        .accessibilityHint(hasOverview && !isSynopsisOpen
                           ? String(localized: "Touche deux fois pour lire le résumé.", bundle: .app)
                           : "")
    }

    /// Ce que la plaque montre, dans l'ordre où on l'écoute : le titre
    /// d'abord, puis ce qui le situe, et le résumé quand il est ouvert.
    private var accessibilityTitle: String {
        var parts = [card.title]
        if hasYear { parts.append(card.displayYear) }
        if let seasons = seasonsText { parts.append(seasons) }
        if let genre, !genre.isEmpty { parts.append(genre) }
        if let artist { parts.append(artist.credit) }
        if card.hasRating {
            parts.append(String(localized: "note \(card.voteAverageText) sur 10", bundle: .app))
        }
        if isSynopsisOpen, let overview = card.overview, !overview.isEmpty {
            parts.append(overview)
        }
        return parts.joined(separator: ", ")
    }

    /// L'artiste du hall of fame à qui ce titre appartient.
    private var artist: HallArtist? { HallOfFameStore.shared.entry(for: card.mediaItem)?.artist }

    private var hasYear: Bool { (card.releaseDate?.count ?? 0) >= 4 }

    // MARK: - L'affiche

    /// L'affiche, entière et à ses proportions.
    ///
    /// Elle remplissait le cadre : une affiche est en 2:3, la carte est plus
    /// étroite que ça une fois la plaque posée, et remplir revenait à couper les
    /// bords de presque toutes les images — un visage décentré, un titre gravé
    /// en bas de l'affiche, la moitié de la composition. Elle tient maintenant
    /// dans la place qui lui reste sans être coupée ; le fond de la carte paraît
    /// de part et d'autre, comme une affiche montée sur un carton.
    private var poster: some View {
        PosterImageView(url: card.posterURL, contentMode: .fit, waitsFor: posterWaitsFor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Le jeu vertical que la parallaxe réclame : neuf points au plus de
            // chaque côté, exactement ce que le décalage peut consommer. Sans
            // lui l'affiche sortirait de son cadre par le haut au premier point
            // de geste, et se ferait couper là où l'on vient de la décoiffer.
            .padding(.vertical, 9)
            .offset(parallax)
            // Le synopsis ouvert, l'affiche recule d'un cran : le texte a la
            // valeur haute, l'image devient le fond dont elle parle.
            .overlay(Ink.ground.opacity(isSynopsisOpen ? 0.45 : 0))
    }

    // MARK: - La plaque

    private var plate: some View {
        // Le voile qui éteignait l'affiche avant le filet est parti avec le
        // recouvrement : il adoucissait un bord franc tombant au milieu de
        // l'image, et il n'y a plus de bord au milieu de rien. Le filet suffit,
        // et l'affiche récupère les quarante-six points qu'il prenait.
        VStack(spacing: 0) {
            PlanEdge(tint: Ink.ruleSet)

            VStack(alignment: .leading, spacing: 0) {
                eyebrow
                titleRow
                    .padding(.top, 9)
                if let artist {
                    HStack(spacing: 10) {
                        HallPortrait(artist, isSmall: true).frame(width: 22)
                        Text(artist.credit)
                            .planFont(13)
                            .foregroundStyle(Ink.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.top, 11)
                }

                if isSynopsisOpen, let overview = card.overview, !overview.isEmpty {
                    synopsis(overview)
                        .padding(.top, 15)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 15)
            .padding(.bottom, 15)
            .frame(maxWidth: .infinity, alignment: .leading)

            PlanEdge(tint: Ink.rule)
            handles
        }
        .background(Ink.ground)
    }

    /// Le résumé, sur sept lignes au plus, quatre en très grand texte : au-delà
    /// il mangerait l'affiche, puis pousserait le bas de la plaque hors de la carte.
    /// Coupé, il se lit en entier dans une feuille.
    private func synopsis(_ overview: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            overviewText(overview)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 7)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownOverviewHeight = $0 }
                // Le même texte sans limite, jamais montré : c'est lui qui dit
                // si le premier est coupé.
                .background(alignment: .top) {
                    overviewText(overview)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullOverviewHeight = $0 }
                        .hidden()
                }

            if isOverviewCut {
                Button(action: onReadMore) {
                    Text("Voir plus", bundle: .app)
                        .planFont(13.5, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                        }
                        .frame(minHeight: 30)
                        // 44 pt de cible autour d'un lien de 13 pt.
                        .contentShape(Rectangle().inset(by: -7))
                }
                .buttonStyle(PressableScaleStyle(scale: 0.96))
                .padding(.top, 5)
            }
        }
    }

    private func overviewText(_ overview: String) -> some View {
        Text(overview)
            .planFont(13.5)
            .foregroundStyle(Ink.ink2)
            .lineSpacing(3.5)
    }

    private var hasOverview: Bool {
        card.overview?.isEmpty == false
    }

    /// L'année et le genre, au-dessus du titre : on lit de quoi il s'agit avant
    /// de lire quoi.
    private var eyebrow: some View {
        Text(eyebrowText)
            .planLabel()
            .foregroundStyle(Ink.ink2)
            .lineLimit(1)
    }

    /// Pour une série, le nombre de saisons s'intercale : c'est lui, et non le
    /// mot « série », qui dit ce qu'on regarde.
    private var eyebrowText: String {
        var parts: [String] = []
        if hasYear { parts.append(card.displayYear) }
        if let seasons = seasonsText { parts.append(seasons) }
        if let genre, !genre.isEmpty { parts.append(genre) }
        // Le tiret ne tient la ligne que s'il est seul : « — · Drame » lisait
        // une valeur absente comme un premier mot.
        return parts.isEmpty ? card.displayYear : parts.joined(separator: " · ")
    }

    private var seasonsText: String? {
        guard card.isSeries, let count = card.seasonCount, count > 0 else { return nil }
        return count == 1
            ? String(localized: "1 saison", bundle: .app)
            : String(localized: "\(count) saisons", bundle: .app)
    }

    private var titleRow: some View {
        HStack(alignment: .bottom, spacing: 14) {
            Text(card.title)
                .planTitle(25)
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            if card.hasRating { rating }
        }
    }

    /// La note, et la mesure qui la situe. Un 8,4 seul ne se compare à rien ; le
    /// filet dit tout de suite où le film tombe sur l'échelle.
    private var rating: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(card.voteAverageText)
                .planFont(13, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(Ink.ink)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Ink.rule)
                    .frame(width: 30, height: 1)
                Rectangle()
                    .fill(Ink.ink2)
                    .frame(width: 30 * ratingFraction, height: 1)
            }
        }
        .padding(.bottom, 3)
        .accessibilityHidden(true)
    }

    private var ratingFraction: CGFloat {
        guard let voteAverage = card.voteAverage else { return 0 }
        return min(1, max(0, CGFloat(voteAverage) / 10))
    }

    /// Le bas de la plaque : le résumé à gauche, la bande-annonce à droite. En
    /// très grand texte, l'un sous l'autre : côte à côte, les deux mots se coupent.
    private var handles: some View {
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            if hasOverview {
                synopsisHandle
            }
            trailerButton
                .overlay(alignment: isStacked ? .top : .leading) {
                    if hasOverview {
                        Rectangle().fill(Ink.rule).frame(width: isStacked ? nil : 1, height: isStacked ? 1 : nil)
                    }
                }
        }
    }

    /// La poignée du synopsis. Elle n'est pas un bouton : c'est toute la carte
    /// qui ouvre et referme — la poignée dit seulement que c'est possible, et
    /// dans quel sens ça va bouger.
    private var synopsisHandle: some View {
        HStack(spacing: 8) {
            Text(isSynopsisOpen ? String(localized: "Fermer", bundle: .app) : String(localized: "Résumé", bundle: .app))
                .planFont(13)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.identity)
            Spacer(minLength: 0)
            SwipeArrowGlyph(direction: isSynopsisOpen ? .down : .up, side: 11)
        }
        .foregroundStyle(Ink.ink2)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    /// La bande-annonce, cherchée au toucher. Sans réponse, le bouton le dit
    /// à sa place : pas de fenêtre pour une vidéo absente.
    private var trailerButton: some View {
        Button(action: onTrailer) {
            HStack(spacing: 8) {
                Text(trailerTitle)
                    .planFont(13)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                ZStack {
                    if trailer == .loading {
                        CinechillSpinner(size: 12)
                    } else if trailer != .missing {
                        DetailGlyph(kind: .play)
                            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                            .frame(width: 14, height: 14)
                    }
                }
                .frame(width: 14, height: 14)
            }
            .foregroundStyle(trailer == .missing ? Ink.ink3 : Ink.ink2)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .disabled(trailer == .loading || trailer == .missing)
    }

    private var trailerTitle: String {
        switch trailer {
        case .idle, .loading: String(localized: "Bande-annonce", bundle: .app)
        case .missing: String(localized: "Pas de bande-annonce", bundle: .app)
        case .failed: String(localized: "Réessayer", bundle: .app)
        }
    }

    // MARK: - Verdict

    /// Le liseré prend la teinte du verdict et s'épaissit d'un demi-point au
    /// seuil : le bord de la carte est le premier endroit où l'œil se poserait
    /// de toute façon.
    @ViewBuilder
    private var verdictBorder: some View {
        if let verdict {
            shape
                .strokeBorder(verdict.tint, lineWidth: isArmed ? 1.5 : 1)
                .opacity(verdictIntensity)
        }
    }


    /// Elle cède la place dès qu'une direction est engagée : à un tiers du
    /// parcours le tampon du verdict a pris le relais, et laisser les deux se
    /// superposer ferait lire deux réponses à la même question.
    private var compass: some View {
        SwipeCompass(engaged: verdict, intensity: verdictIntensity, isArmed: isArmed)
            // Elle reste tant qu'un verdict est en cours, même si le doigt a
            // quitté la zone qui l'avait fait apparaître : c'est elle qui porte
            // le retour du geste, il ne peut pas s'éteindre en cours de route.
            .opacity((showsCompass || verdict != nil) ? 1 : 0)
            .animation(SwipeMotion.unfold, value: showsCompass)
    }

}

/// Le résumé entier, par-dessus le deck. La feuille prend la hauteur du texte
/// et défile quand il dépasse l'écran.
struct SwipeSynopsisSheet: View {
    let title: String
    let overview: String

    @State private var height: CGFloat = 360

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .planTitle(24)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                Text(overview)
                    .planFont(16)
                    .foregroundStyle(Ink.ink)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 30)
            .padding(.bottom, 24)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground2)
    }
}

#Preview("La planche") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        VStack(spacing: 24) {
            SwipeCardView(
                card: .preview,
                genre: "Science-fiction",
                verdict: .seen,
                verdictIntensity: 1,
                isArmed: true
            )
            .frame(width: 290, height: 470)
        }
    }
}

extension SwipeCard {
    /// La carte des aperçus et de la démonstration hors ligne.
    static var preview: SwipeCard {
        SwipeCard(
            tmdbId: 157336,
            title: "Interstellar",
            posterPath: nil,
            overview: "Dans un futur proche, la Terre se meurt : les récoltes brûlent et les tempêtes de poussière avalent les villes. Un ancien pilote de la NASA est recruté pour franchir un trou de ver et chercher, de l'autre côté, un monde où l'humanité pourrait recommencer.",
            voteAverage: 8.4,
            voteCount: 34000,
            genreIds: [12, 18, 878],
            releaseDate: "2014-11-05",
            source: "pillars"
        )
    }
}
