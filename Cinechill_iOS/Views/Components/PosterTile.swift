//
//  PosterTile.swift
//  Cinechill_iOS
//

import SwiftUI

/// L'affiche, à n'importe quelle taille.
///
/// Le seul composant que la galerie et la watchlist partagent : elles n'ont
/// aucune structure en commun, mais la tuile d'affiche n'a aucune raison
/// d'exister en double. S'appuie sur `PosterImageCache` plutôt que sur
/// `AsyncImage`, pour que les affiches déjà vues ailleurs dans l'app
/// s'affichent instantanément.
struct PosterTile: View {
    let posterPath: String?
    let title: String
    let width: CGFloat
    var cornerRadius: CGFloat = Metrics.radius

    private var height: CGFloat { width * 3 / 2 }

    var body: some View {
        PosterSurface(
            posterPath: posterPath,
            title: title,
            cornerRadius: cornerRadius,
            size: PosterSize(width: width)
        )
            .frame(width: width, height: height)
            .accessibilityLabel(title)
    }
}

/// L'affiche qui prend la largeur qu'on lui donne, au ratio 2/3.
///
/// C'est la variante dont les grilles ont besoin : `PosterTile` impose sa
/// largeur, ce qui interdit un `LazyVGrid` à colonnes flexibles — et c'est ce
/// qui avait justifié l'existence d'un second composant de carte.
struct PosterFrame: View {
    let posterPath: String?
    let title: String
    var cornerRadius: CGFloat = Metrics.radius

    var body: some View {
        PosterSurface(posterPath: posterPath, title: title, cornerRadius: cornerRadius)
            .aspectRatio(2 / 3, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(title)
    }
}

/// Le dessin commun aux deux : l'image, son masque, son filet. Sans ombre
/// portée — le liseré suffit à détacher l'affiche de la nuit, et l'ombre était
/// le dernier effet décoratif du composant le plus répété de l'app.
private struct PosterSurface: View {
    let posterPath: String?
    let title: String
    let cornerRadius: CGFloat
    /// Les grilles passent par `PosterFrame`, dont la largeur n'est connue
    /// qu'à la mise en page : elles gardent la taille moyenne.
    var size: PosterSize = .medium

    private var url: URL? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size.rawValue)\(posterPath)")
    }

    var body: some View {
        // Le titre est toujours dessous : il tient la place pendant le
        // chargement et reste lisible si l'affiche n'arrive jamais (404), au
        // lieu d'une icône générique qui ne distingue aucun film d'un autre.
        ZStack {
            fallback
            if url != nil {
                PosterImageView(url: url, showsPlaceholder: false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Ink.rule, lineWidth: 1)
        )
    }

    /// Sans affiche, on montre le titre plutôt qu'une icône générique : c'est
    /// la seule chose qui permette encore de reconnaître le film.
    private var fallback: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Ink.ground3
                Text(title)
                    .font(.system(size: max(8, side * 0.11), weight: .medium)) // enfermé dans l'affiche
                    .foregroundStyle(Ink.ink2)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(side * 0.12)
            }
        }
    }
}

/// Une affiche et son titre, dans une grille.
///
/// Le seul gabarit de vignette de l'application. Il remplace à la fois le
/// `posterCell` privé de l'accueil et `ContentCardView`, qui disaient la même
/// chose avec deux dessins, deux typographies et deux jeux de pastilles d'état.
///
/// Deux lignes sont réservées au titre quoi qu'il arrive : sans hauteur fixe, un
/// titre court et un titre long ne donnent pas la même hauteur de cellule, et
/// les affiches se désalignent d'une rangée à l'autre.
struct PosterCell: View {
    let posterPath: String?
    let title: String
    var inGallery: Bool = false
    var inWatchlist: Bool = false
    /// Le badge « vu 3 fois » de la galerie, à partir de deux.
    var viewCount: Int = 1
    /// L'année, juste sous le titre, quand elle aide à reconnaître le film.
    /// Le titre ne réserve alors plus ses deux lignes : elle le suit de près.
    var year: String?

    /// Hauteur réservée au titre — deux lignes à 11 pt.
    static let titleHeight: CGFloat = 29
    /// La même, au rythme du texte (Dynamic Type).
    @ScaledMetric(relativeTo: .caption2) private var titleHeight = PosterCell.titleHeight

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PosterFrame(posterPath: posterPath, title: title)
                .overlay(alignment: .topTrailing) {
                    LibraryMark(inGallery: inGallery, inWatchlist: inWatchlist)
                        .padding(6)
                }
                .overlay(alignment: .topTrailing) {
                    if viewCount > 1 { RewatchBadge(count: viewCount) }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .planFont(11)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let year {
                    Text(verbatim: year)
                        .planFont(11)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: titleHeight, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        title
            + (year.map { ", \($0)" } ?? "")
            + (inGallery ? String(localized: ", déjà vu", bundle: .app) : "")
            + (viewCount > 1 ? ", " + String(localized: "vu \(viewCount) fois", bundle: .app) : "")
            + (inWatchlist ? String(localized: ", dans ta watchlist", bundle: .app) : "")
    }
}

#Preview("Affiches") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        VStack(spacing: 30) {
            HStack(alignment: .bottom, spacing: 10) {
                PosterTile(posterPath: nil, title: "Blade Runner", width: 40)
                PosterTile(posterPath: nil, title: "Interstellar", width: 60)
                PosterTile(posterPath: nil, title: "Le Fabuleux Destin d'Amélie Poulain", width: 80)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
                spacing: 14
            ) {
                PosterCell(posterPath: nil, title: "Blade Runner 2049", inGallery: true)
                PosterCell(posterPath: nil, title: "Interstellar", inWatchlist: true)
                PosterCell(posterPath: nil, title: "Premier Contact")
            }
            .padding(.horizontal, Metrics.margin)
        }
    }
}

/// La plaque de nuit posée en bas d'une affiche de série.
///
/// Elle dit ce qu'on sait — « 3 saisons », « Saison 2 » — et jamais ce que
/// c'est : on n'écrit pas « série », le compte le dit et il est plus utile que
/// l'étiquette. C'est le dessin du bandeau d'ancienneté des films en salle.
struct PosterPlate: View {
    let text: String

    var body: some View {
        Text(text)
            .planFont(9, weight: .semibold)
            .tracking(1.2)
            .textCase(.uppercase)
            .monospacedDigit()
            .foregroundStyle(Ink.ink)
            .lineLimit(1)
            // « 3 SAISONS » demande 78 pt à 9 pt espacé : sans réduction
            // possible, la plaque se coupait sur presque toutes les affiches.
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                Ink.ground.opacity(0.86),
                in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
            )
            .padding(5)
    }
}

/// « 3 » et le logo : le film a été vu trois fois.
///
/// Le nombre, puis le C de Cinechill, sur la plaque de nuit des autres
/// étiquettes d'affiche. En haut à droite, le coin que ni le cœur (en bas à
/// droite) ni « Saison 2 » (à gauche) n'occupent dans la galerie.
struct RewatchBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            Text(verbatim: "\(count)")
                .planFont(11, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(Ink.ink)
            CinechillMark()
                .frame(width: 17, height: 17)
                // Le dessin laisse de l'air autour du C : on le reprend.
                .padding(-2)
                // Une seule image par badge : le logo est fait de flous et de
                // dégradés, et une bande en porte des dizaines.
                .drawingGroup()
        }
        .fixedSize()
        .padding(.leading, 5)
        .padding(.trailing, 3)
        .padding(.vertical, 2)
        .background(
            Ink.ground.opacity(0.86),
            in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        )
        // Sur la plus petite affiche de la galerie, un texte agrandi la
        // couvrirait entière.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(3)
        .accessibilityHidden(true)
    }
}

/// Les deux tailles d'affiche que l'app demande à TMDB.
///
/// Toutes les tuiles demandaient `w342`, celles de 30 points de la watchlist
/// comme celles des grilles : trois à six fois les octets nécessaires sur les
/// listes. Deux tailles seulement, pour que les écrans continuent de partager
/// leurs affiches en cache.
enum PosterSize: String {
    /// Jusqu'à 63 points : 189 pixels en @3x, `w185` suffit.
    case small = "w185"
    /// La vignette de la fiche (64 points) reste ici, avec les grilles et les
    /// rangées : elle retrouve l'affiche qu'on vient de toucher.
    case medium = "w342"
    /// Au-delà de 160 points, sur iPad seulement : la tête d'une fiche.
    case large = "w500"

    init(width: CGFloat) {
        self = width < 64 ? .small : width < 160 ? .medium : .large
    }
}
