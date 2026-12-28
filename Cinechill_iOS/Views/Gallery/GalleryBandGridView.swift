//
//  GalleryBandGridView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Une bande ouverte en grille plein écran.
///
/// C'est le mode « je cherche un titre précis », que la vue en bandes ne
/// couvre pas : elle donne la forme de la collection, pas l'accès à un film.
struct GalleryBandGridView: View {
    let opened: GalleryBand
    let model: GalleryViewModel

    /// Une saga se relit dans le modèle : on y ajoute des films sans la quitter.
    /// Les autres rangées restent telles qu'on les a ouvertes.
    private var band: GalleryBand {
        opened.missing.isEmpty ? opened : model.sagaBand(id: opened.id) ?? opened
    }

    @State private var openedItem: MediaItem?

    /// Trois colonnes, comme « Le Rayon » : sur un écran de balayage, le nombre
    /// de titres qu'on embrasse d'un coup d'œil *est* la fonction.
    @Environment(\.horizontalSizeClass) private var widthClass
    private var columns: [GridItem] { GridItem.posters(widthClass) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LazyVGrid(columns: columns, spacing: 14) {
                    // Les tuiles de la frise, pas ses entrées : trois saisons de la
                    // même série restent une affiche, ici comme dans la bande.
                    ForEach(band.tiles) { tile in
                        if let destination = tile.destination {
                            NavigationLink(value: destination) {
                                PosterCell(
                                    posterPath: tile.posterPath,
                                    title: tile.title,
                                    viewCount: tile.viewCount
                                )
                                .overlay(alignment: .topLeading) {
                                    if let plate = tile.plate {
                                        PosterPlate(text: plate)
                                    }
                                }
                            }
                            .buttonStyle(PressableScaleStyle(scale: 0.96))
                        }
                    }
                    ForEach(band.missing) { part in
                        MissingFilmTile(part: part, width: nil, showsTitle: true) { openedItem = $0 }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 16)

                if !band.missing.isEmpty {
                    Text("Touche un film qui manque pour l'ajouter à ta watchlist.", bundle: .app)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 20)
                }
            }
            .padding(.bottom, 28)
            .foldsTabBar()
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(band.title) {
                PlanHeaderCount(value: band.countText)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openedItem) { ItemDetailView(item: $0) }
    }
}
