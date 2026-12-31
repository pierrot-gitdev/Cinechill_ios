//
//  WatchlistTile.swift
//  Cinechill_iOS
//

import SwiftUI

/// Une affiche de la watchlist : où la regarder, qui la conseille, et dessous
/// le titre, une information et le temps qu'il lui reste.
///
/// Les trois lignes sont toujours là, même vides : les affiches d'une rangée
/// gardent la même hauteur.
struct WatchlistTile: View {
    let item: WatchlistItem
    let expiry: WatchlistExpiry?
    let line: String?
    let platform: StreamingPlatform?
    /// La plateforme est une des tiennes, ou tu n'en as déclaré aucune.
    let isLaunchable: Bool
    /// `nil` dans une grille : l'affiche prend la largeur de sa colonne.
    let width: CGFloat?
    let isWriting: Bool
    /// `nil` hors d'une sélection.
    let isSelected: Bool?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isSoon: Bool { expiry?.isSoon == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            LibraryPoster(posterPath: item.entry.posterPath, title: item.entry.title, width: width)
                .overlay(alignment: .topLeading) {
                    if let season = item.entry.seasonFacts?.season {
                        PosterPlate(text: String(localized: "Saison \(season)", bundle: .app))
                            // L'avatar garde son coin.
                            .padding(.trailing, item.entry.isRecommended ? 26 : 0)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let friend = item.entry.recommendedBy.first {
                        HallAvatar(seed: friend.uid, initial: friend.initial, url: friend.avatarURL, size: 22)
                            .overlay(Circle().strokeBorder(Ink.ground, lineWidth: 1.5))
                            .padding(5)
                    }
                }
                .overlay(alignment: .bottomLeading) { logo }
                .overlay(alignment: .bottomTrailing) {
                    // Ce qu'on vient d'écrire n'est montré qu'une fois confirmé :
                    // d'ici là, l'attente se lit sur l'affiche.
                    if isWriting {
                        CinechillSpinner(size: 14)
                            .padding(4)
                            .background(Ink.ground.opacity(0.8), in: Circle())
                            .padding(4)
                    }
                }
                .overlay {
                    if let isSelected {
                        LibrarySelectionMark(isOn: isSelected)
                            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                    }
                }
                .padding(.bottom, 4)

            Text(item.entry.title)
                .planFont(12)
                .foregroundStyle(Ink.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1, reservesSpace: true)
                .multilineTextAlignment(.leading)

            Text(verbatim: line ?? " ")
                .planFont(11)
                .monospacedDigit()
                .foregroundStyle(isSoon ? Ink.warn : Ink.ink2)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1, reservesSpace: true)
                // Coupé au milieu : un nom long mangeait « et 1 autre ».
                .truncationMode(.middle)

            Group {
                if let expiry {
                    PlanProgressRule(
                        fraction: expiry.fraction, showsMarker: false, tint: isSoon ? Ink.warn : Ink.ink2
                    )
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .padding(.top, 2)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(isWriting ? String(localized: "Enregistrement…", bundle: .app) : "")
    }

    @ViewBuilder
    private var logo: some View {
        if let platform {
            Group {
                if let url = platform.logoURL {
                    PosterImageView(url: url)
                } else {
                    Text(platform.shortLabel)
                        .font(.system(size: 9, weight: .semibold)) // enfermé dans le logo
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Ink.ground3)
                }
            }
            .frame(width: 22, height: 22)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            // En gris : le film y est, mais pas pour toi.
            .saturation(isLaunchable ? 1 : 0)
            .opacity(isLaunchable ? 1 : 0.75)
            .padding(5)
        }
    }

    private var spoken: String {
        var parts = [item.entry.title]
        if let season = item.entry.seasonFacts?.season {
            parts.append(String(localized: "Saison \(season)", bundle: .app))
        }
        if let line { parts.append(line) }
        if let expiry, !isSoon { parts.append(expiry.label) }
        if let who = item.entry.recommendedByText, who != line { parts.append(who) }
        if let platform {
            parts.append(String(localized: "Disponible sur \(platform.name)", bundle: .app))
            if !isLaunchable { parts.append(String(localized: "Hors de tes plateformes", bundle: .app)) }
        } else if item.providerIDs.isEmpty, item.knowsProviders {
            parts.append(String(localized: "Sur aucune plateforme", bundle: .app))
        }
        return parts.joined(separator: ", ")
    }
}

/// Un groupe ouvert en grand. Il se relit dans le modèle : un film qu'on y
/// range en sort, et la page se referme avec le dernier.
struct WatchlistGroupGrid<Tile: View>: View {
    let groupID: String
    let model: WatchlistViewModel
    let columns: [GridItem]
    @ViewBuilder let tile: (WatchlistItem, WatchlistGroup, @escaping (MediaItem) -> Void) -> Tile

    /// La fiche ouverte depuis la page. Tenue par l'onglet, qui tait ses
    /// messages quand elle est devant.
    @Binding var opened: MediaItem?
    @Environment(\.dismiss) private var dismiss

    private var group: WatchlistGroup? { model.groups.first { $0.id == groupID } }

    var body: some View {
        ScrollView {
            if let group {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(group.items) { item in
                        tile(item, group) { opened = $0 }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .foldsTabBar()
            }
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(group?.title ?? "") {
                PlanHeaderCount(value: (group?.items.count ?? 0).formatted(.number.locale(AppLanguage.current.locale)))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { ItemDetailView(item: $0) }
        .onChange(of: group == nil) { _, isGone in
            // Une fiche ouverte par-dessus reste : on referme à son retour.
            if isGone, opened == nil { dismiss() }
        }
        .onChange(of: opened) { _, item in
            if item == nil, group == nil { dismiss() }
        }
    }
}
