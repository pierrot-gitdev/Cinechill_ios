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

/// La carte du deck : l'affiche, bord à bord, et sa légende posée dessus.
///
/// La carte a les proportions d'une affiche, elle n'a donc ni marge ni cadre
/// autour de l'image. La légende est une barre sur un aplat presque opaque, en
/// bas : le titre y garde la même valeur quelle que soit l'affiche. Le résumé
/// la fait grandir vers le haut.
struct SwipeCardView: View {
    /// L'écart entre la barre et les bords de la carte.
    private static let barInset: CGFloat = 8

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
    /// Le doigt est posé sur la carte : on nomme les trois issues.
    var showsCompass = false
    /// Les premières cartes montrent toutes les directions. Ensuite, seule
    /// celle que le geste engage s'affiche.
    var showsAllDirections = true
    /// La place que la barre prend en bas de la carte : la colonne des réponses
    /// se cale au-dessus, pour ne pas couvrir le titre.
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
        ZStack(alignment: .bottom) {
            poster
                .contentShape(Rectangle())
                // Le double tap passe en premier : un tap seul n'ouvre le
                // synopsis qu'une fois sûr qu'aucun second ne suit. La barre,
                // elle, ne connaît que le tap seul et répond sans délai.
                .gesture(
                    TapGesture(count: 2).onEnded(onDoubleTap)
                        .exclusively(before: TapGesture().onEnded(onTap))
                )
            plate
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onPlateHeight?($0 + Self.barInset) }
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .padding(Self.barInset)
        }
        .overlay(alignment: .topLeading) {
            if card.inTheaters { theaterBadge }
        }
        .overlay(compass)
        .overlay(shape.strokeBorder(Ink.rule, lineWidth: 1))
        .overlay(verdictBorder)
        .background(Ink.ground3)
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
        if card.inTheaters { parts.append(String(localized: "Au cinéma", bundle: .app)) }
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

    /// L'affiche remplit la carte. Elles sont toutes deux à 2:3, à un cheveu
    /// près selon les films : ce cheveu est rogné plutôt que montré en marge.
    private var poster: some View {
        Color.clear
            .overlay {
                PosterImageView(url: card.posterURL, contentMode: .fill, waitsFor: posterWaitsFor)
            }
            .clipped()
            // Le synopsis ouvert, l'affiche recule d'un cran : le texte a la
            // valeur haute, l'image devient le fond dont elle parle.
            .overlay(Ink.ground.opacity(isSynopsisOpen ? 0.45 : 0))
    }

    private var theaterBadge: some View {
        Text("Au cinéma", bundle: .app)
            .planFont(13, weight: .bold)
            .foregroundStyle(Ink.ground)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Ink.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .padding(12)
            .allowsHitTesting(false)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    // MARK: - La plaque

    private var plate: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow

            if let artist {
                HStack(spacing: 10) {
                    HallPortrait(artist, isSmall: true).frame(width: 22)
                    Text(artist.credit)
                        .planFont(13)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.top, 10)
            }

            if isSynopsisOpen, let overview = card.overview, !overview.isEmpty {
                synopsis(overview)
                    .padding(.top, 14)
                    .transition(.opacity)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.ground3.opacity(0.93), in: shape)
        .overlay(shape.strokeBorder(Ink.rule, lineWidth: 1))
    }

    /// Le résumé, sur sept lignes au plus, quatre en très grand texte : au-delà
    /// il mangerait l'affiche, puis pousserait le bas de la plaque hors de la carte.
    /// Coupé, il se lit en entier dans une feuille.
    private func synopsis(_ overview: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            overviewText(overview)
                // En très grand texte la barre sortirait de la carte.
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 7)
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

    /// L'année, le nombre de saisons, le genre et la note, sous le titre.
    private var metaText: String {
        var parts: [String] = []
        if let release = theaterRelease {
            parts.append(release)
        } else if hasYear {
            parts.append(card.displayYear)
        }
        if let seasons = seasonsText { parts.append(seasons) }
        if let genre, !genre.isEmpty { parts.append(genre) }
        // La note d'un film sorti cette semaine repose sur trois votes.
        if card.hasRating, !card.inTheaters { parts.append(card.voteAverageText) }
        // Le tiret ne tient la ligne que s'il est seul.
        return parts.isEmpty ? card.displayYear : parts.joined(separator: " · ")
    }

    /// « Sorti le 17 décembre », pour un film à l'affiche.
    private var theaterRelease: String? {
        guard card.inTheaters, let raw = card.releaseDate,
              let date = try? Date(raw, strategy: .iso8601.year().month().day())
        else { return nil }
        let day = date.formatted(.dateTime.day().month(.wide).locale(AppLanguage.current.locale))
        return String(localized: "Sorti le \(day)", bundle: .app)
    }

    private var seasonsText: String? {
        guard card.isSeries, let count = card.seasonCount, count > 0 else { return nil }
        return count == 1
            ? String(localized: "1 saison", bundle: .app)
            : String(localized: "\(count) saisons", bundle: .app)
    }

    /// Le titre, ce qui le situe et les deux boutons. Côte à côte quand tout
    /// tient ; sur une carte étroite la ligne de détails passe dessous, sur
    /// toute la largeur ; en très grand texte les boutons passent dessous aussi.
    @ViewBuilder
    private var titleRow: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    title(lines: 2)
                    meta(lines: 2)
                }
                buttons
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        title(lines: 1)
                        meta(lines: 1)
                    }
                    Spacer(minLength: 0)
                    buttons
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        title(lines: 2)
                        Spacer(minLength: 0)
                        buttons
                    }
                    meta(lines: 1)
                }
            }
        }
    }

    private func title(lines: Int) -> some View {
        Text(card.title)
            .planTitle(20)
            .foregroundStyle(Ink.ink)
            .lineLimit(lines)
            .minimumScaleFactor(0.75)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Sans bande-annonce, la ligne le dit : une icône éteinte ne l'explique pas.
    private func meta(lines: Int) -> some View {
        Text(trailer == .missing
             ? String(localized: "Pas de bande-annonce", bundle: .app)
             : metaText)
            .planFont(13)
            .foregroundStyle(Ink.ink2)
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if hasOverview { synopsisButton }
            trailerButton
        }
    }

    private var synopsisButton: some View {
        Button(action: onTap) {
            roundIcon {
                Image(systemName: isSynopsisOpen ? "chevron.down" : "text.alignleft")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        .accessibilityLabel(isSynopsisOpen
                            ? String(localized: "Fermer", bundle: .app)
                            : String(localized: "Résumé", bundle: .app))
    }

    /// La bande-annonce, cherchée au toucher.
    private var trailerButton: some View {
        Button(action: onTrailer) {
            roundIcon {
                switch trailer {
                case .loading:
                    CinechillSpinner(size: 14)
                case .failed:
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                case .idle, .missing:
                    DetailGlyph(kind: .play)
                        .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                }
            }
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        .disabled(trailer == .loading || trailer == .missing)
        .opacity(trailer == .missing ? 0.4 : 1)
        .accessibilityLabel(trailer == .failed
                            ? String(localized: "Réessayer", bundle: .app)
                            : String(localized: "Bande-annonce", bundle: .app))
    }

    private func roundIcon(@ViewBuilder _ icon: () -> some View) -> some View {
        icon()
            .foregroundStyle(Ink.ink)
            .frame(width: 44, height: 44)
            .background(Ink.ink.opacity(0.12), in: Circle())
            .contentShape(Circle())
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
        SwipeCompass(engaged: verdict, intensity: verdictIntensity, isArmed: isArmed, showsAll: showsAllDirections)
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
