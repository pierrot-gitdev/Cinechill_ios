//
//  GallerySagaViews.swift
//  Cinechill_iOS
//

import SwiftUI

/// « Sagas à finir » : une carte par saga commencée, le premier film qui
/// manque en image.
struct SagasToFinishRow: View {
    let sagas: [GallerySaga]
    let onAll: () -> Void
    let onOpen: (GallerySaga) -> Void

    /// Au-delà, on ouvre la liste entière.
    private static let shown = 12

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: onAll) {
                LibraryShelfHeader(title: String(localized: "Sagas à finir", bundle: .app), count: sagas.count)
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Tout voir", bundle: .app))

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 8) {
                    ForEach(sagas.prefix(Self.shown)) { saga in
                        Button { onOpen(saga) } label: { card(saga) }
                            .buttonStyle(PressableScaleStyle(scale: 0.96))
                    }
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollClipDisabled()
        }
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func card(_ saga: GallerySaga) -> some View {
        HStack(spacing: 10) {
            PosterTile(posterPath: saga.missing.first?.posterPath, title: "", width: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(saga.name)
                    .planFont(13)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(saga.seenText)
                    .planFont(11)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .frame(width: typeSize.isAccessibilitySize ? 270 : 196)
        .frame(maxHeight: .infinity)
        .background(Ink.ground2, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).strokeBorder(Ink.rule, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Un film qui manque à une saga. Un toucher l'ajoute à la watchlist ; une fois
/// dedans, il ouvre sa fiche.
struct MissingFilmTile: View {
    let part: SagaPart
    /// `nil` dans une grille : l'affiche prend la largeur de sa colonne.
    let width: CGFloat?
    var showsTitle = false
    let onOpen: (MediaItem) -> Void

    @EnvironmentObject private var libraryStore: LibraryStore

    /// La hauteur que `PosterCell` réserve au titre, à côté de laquelle il se pose.
    @ScaledMetric(relativeTo: .caption2) private var titleHeight = PosterCell.titleHeight

    private var item: MediaItem { part.swipeCard.mediaItem }
    private var isQueued: Bool { libraryStore.isInWatchlist(item) }
    /// Rien n'est coché avant la réponse du serveur : l'attente se montre.
    private var isPending: Bool { libraryStore.pendingStatus(for: item) != nil }

    var body: some View {
        Button {
            if isQueued { onOpen(item) } else { libraryStore.addToWatchlist(item) }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                LibraryPoster(posterPath: part.posterPath, title: part.title, width: width)
                    .overlay {
                        Ink.ground.opacity(0.62)
                            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                    }
                    .overlay { mark }
                if showsTitle {
                    Text(part.title)
                        .planFont(11)
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: titleHeight, alignment: .topLeading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .disabled(isPending)
        .contextMenu {
            Button { onOpen(item) } label: {
                Label(String(localized: "Voir la fiche", bundle: .app), systemImage: "info.circle")
            }
            Button { libraryStore.addToGallery(item) } label: {
                Label(String(localized: "Je l'ai déjà vu", bundle: .app), systemImage: "checkmark")
            }
            .disabled(isPending)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part.title)
        .accessibilityValue(state)
        .accessibilityHint(isQueued
            ? String(localized: "Ouvre la fiche", bundle: .app)
            : String(localized: "L'ajoute à ta watchlist", bundle: .app))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Voir la fiche", bundle: .app)) { onOpen(item) }
        .accessibilityAction(named: Text("Je l'ai déjà vu", bundle: .app)) { libraryStore.addToGallery(item) }
    }

    private var state: String {
        if isPending { return String(localized: "Enregistrement…", bundle: .app) }
        return isQueued
            ? String(localized: "Dans ta watchlist", bundle: .app)
            : String(localized: "Pas encore vu", bundle: .app)
    }

    @ViewBuilder
    private var mark: some View {
        if isPending {
            CinechillSpinner(size: 20)
        } else {
            Image(systemName: isQueued ? "bookmark.fill" : "plus")
                .font(.system(size: 15, weight: .semibold)) // enfermé dans la pastille
                .foregroundStyle(Ink.ink)
                .frame(width: 34, height: 34)
                .background(Ink.ground.opacity(0.75), in: Circle())
                .overlay(Circle().strokeBorder(Ink.ruleSet, lineWidth: 1))
        }
    }
}

/// Le rangement par saga n'a rien à montrer : on les cherche, on n'a pas pu les
/// charger, ou aucun film n'en fait partie.
struct GallerySagaStatus: View {
    let isLoading: Bool
    let failed: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            if isLoading {
                CinechillSpinner(size: 26)
                    .accessibilityLabel(String(localized: "On cherche tes sagas", bundle: .app))
            } else {
                Text(failed
                     ? String(localized: "On n'a pas pu charger tes sagas.", bundle: .app)
                     : String(localized: "Aucun de ces films ne fait partie d'une saga.", bundle: .app))
                    .planFont(14)
                    .foregroundStyle(Ink.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if failed {
                    PlanSecondaryButton(
                        title: String(localized: "Réessayer", bundle: .app), height: Metrics.control, action: onRetry
                    )
                    .frame(maxWidth: 220)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 34)
        .padding(.vertical, 56)
    }
}
