//
//  GalleryBandGridView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Une bande ouverte en grille plein écran.
///
/// C'est le mode « je cherche un titre précis », que la vue en bandes ne
/// couvre pas : elle donne la forme de la collection, pas l'accès à un film.
///
/// Elle se relit dans le modèle : un titre retiré depuis sa fiche en sort, et
/// la page se referme avec le dernier.
struct GalleryBandGridView<Tile: View>: View {
    let opened: GalleryBand
    let model: GalleryViewModel
    /// La même tuile que dans la galerie, avec son cœur et ses actions.
    @ViewBuilder let tile: (GalleryTile) -> Tile

    private var current: GalleryBand? { model.band(id: opened.id) }
    /// Vidée, elle garde son titre le temps de se refermer.
    private var band: GalleryBand {
        current ?? GalleryBand(id: opened.id, title: opened.title, subtitle: nil, entries: [])
    }

    @State private var openedItem: MediaItem?
    @State private var isShown = false
    @Environment(\.dismiss) private var dismiss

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
                        self.tile(tile)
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
        .onAppear {
            isShown = true
            if current == nil { dismiss() }
        }
        .onDisappear { isShown = false }
        // Une fiche ouverte par-dessus reste : on referme à son retour.
        .onChange(of: current == nil) { _, isGone in
            if isGone, isShown { dismiss() }
        }
    }
}
