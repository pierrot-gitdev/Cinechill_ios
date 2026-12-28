//
//  PublicGalleryView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La galerie entière de quelqu'un d'autre, ouverte depuis son profil.
///
/// Le profil n'en montre qu'une douzaine d'affiches. Ici, tous ses films,
/// rangés en bandes par le même `GalleryViewModel` que la galerie de l'app :
/// mêmes axes (époque, genre, ajouts, note), même taille d'affiche selon le
/// volume de la bande. Rien ne s'y modifie : pas de cœur à poser, pas de
/// retrait. Une affiche ouvre la fiche du film.
struct PublicGalleryView: View {
    let profile: PublicProfile

    @EnvironmentObject private var socialStore: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Facultatif : le profil s'ouvre aussi depuis des feuilles qui ne
    /// transmettent pas le catalogue. Sans lui, les bandes de genre portent
    /// le numéro TMDB du genre au lieu de son nom.
    @Environment(MediaCatalog.self) private var catalog: MediaCatalog?

    @State private var model = GalleryViewModel(isOwn: false)
    @State private var phase: Phase = .loading
    @State private var entries: [GalleryEntry] = []
    /// La personne dont `entries` est la galerie.
    @State private var loadedProfileID: String?

    private enum Phase: Equatable {
        case loading
        case loaded
        case failed
        case unavailable
    }

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()

            switch phase {
            case .loading:
                CinechillSpinner(size: 26)
            case .failed:
                failedState
            case .unavailable:
                message(String(localized: "Ce profil n'est pas accessible.", bundle: .app))
            case .loaded:
                if entries.isEmpty {
                    message(String(localized: "Sa galerie est vide pour l'instant.", bundle: .app))
                } else {
                    content
                }
            }
        }
        .safeAreaInset(edge: .top) {
            PlanHeader(String(localized: "Sa galerie", bundle: .app)) {
                if phase == .loaded, !entries.isEmpty {
                    PlanHeaderCount(value: entries.count.formatted(.number.locale(AppLanguage.current.locale)))
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: profile.id) {
            await load()
            await catalog?.loadIfNeeded()
            syncModel()
        }
        .onChange(of: catalog?.genreNames) { _, _ in syncModel() }
    }

    private func syncModel() {
        model.update(entries: entries, genreNames: catalog?.genreNames ?? [:])
    }

    // MARK: - Contenu

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(model.bands) { band in
                            bandView(band)
                        }
                    }
                    .padding(.top, 14)
                    .padding(.bottom, 26)
                } header: {
                    axisPicker
                }
            }
            .foldsTabBar()
        }
        // Le même changement d'axe que la galerie de l'app : il répond à un
        // appui, il part vite et se pose doucement.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: model.axis)
    }

    private var axisPicker: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(GalleryAxis.allCases) { axis in
                    PlanChip(title: axis.label, isOn: model.axis == axis) {
                        model.axis = axis
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 12)

            PlanEdge()
        }
        .background(PlanGround())
    }

    private func bandView(_ band: GalleryBand) -> some View {
        let posterWidth = model.posterWidth(for: band)

        return VStack(alignment: .leading, spacing: 8) {
            NavigationLink {
                PublicGalleryBandGrid(band: band)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            bandTitle(band)
                            bandSubtitle(band)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            bandTitle(band)
                            bandSubtitle(band)
                        }
                    }

                    Spacer(minLength: 0)

                    Text(verbatim: band.count.formatted(.number.locale(AppLanguage.current.locale)))
                        .planLabel()
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Metrics.margin)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(band.tiles) { tile in
                        if let item = tile.destination {
                            NavigationLink {
                                ItemDetailView(item: item)
                            } label: {
                                PosterTile(posterPath: tile.posterPath, title: tile.title, width: posterWidth)
                                    .overlay(alignment: .bottomTrailing) {
                                        if tile.isLoved, posterWidth >= 48 {
                                            LovedMark()
                                        }
                                    }
                            }
                            .buttonStyle(PressableScaleStyle(scale: 0.96))
                            .accessibilityValue(tile.isLoved ? String(localized: "coup de cœur", bundle: .app) : "")
                        }
                    }
                }
                .padding(.horizontal, Metrics.margin)
            }
            .scrollClipDisabled()
        }
    }

    private func bandTitle(_ band: GalleryBand) -> some View {
        Text(band.title)
            .planTitle(16)
            .foregroundStyle(Ink.ink)
            .monospacedDigit()
            .fixedSize()
    }

    @ViewBuilder
    private func bandSubtitle(_ band: GalleryBand) -> some View {
        if let subtitle = band.subtitle {
            Text(subtitle)
                .planLabel()
                .foregroundStyle(Ink.ink2)
        }
    }

    // MARK: - États

    private func message(_ text: String) -> some View {
        Text(text)
            .planFont(13)
            .foregroundStyle(Ink.ink2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 34)
    }

    private var failedState: some View {
        VStack(spacing: 14) {
            message(String(localized: "On n'a pas pu charger sa galerie.", bundle: .app))
            PlanSecondaryButton(title: String(localized: "Réessayer", bundle: .app), height: Metrics.control) {
                Task {
                    await load()
                    syncModel()
                }
            }
            .padding(.horizontal, 34)
        }
    }

    // MARK: - Chargement

    /// La tâche repart à chaque retour depuis une fiche film. Une galerie déjà
    /// affichée ne se relit pas : la roue la remplaçait, et la grille perdait
    /// l'endroit où l'on s'était arrêté.
    private func load() async {
        guard phase != .loaded || loadedProfileID != profile.id else { return }
        phase = .loading
        do {
            entries = try await socialStore.publicGallery(uid: profile.id)
            loadedProfileID = profile.id
            phase = .loaded
        } catch is CancellationError {
            return
        } catch SocialError.targetNotFound {
            phase = .unavailable
        } catch {
            phase = .failed
        }
    }
}

/// Une bande de sa galerie, en grille plein écran : le même rôle que
/// `GalleryBandGridView`, avec des liens qui portent leur destination. Le
/// profil s'ouvre dans des piles (une feuille de notification, la
/// recherche) qui ne déclarent pas toutes une destination pour `MediaItem`.
private struct PublicGalleryBandGrid: View {
    let band: GalleryBand

    @Environment(\.horizontalSizeClass) private var widthClass
    private var columns: [GridItem] { GridItem.posters(widthClass) }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(band.tiles) { tile in
                    if let item = tile.destination {
                        NavigationLink {
                            ItemDetailView(item: item)
                        } label: {
                            PosterCell(posterPath: tile.posterPath, title: tile.title)
                        }
                        .buttonStyle(PressableScaleStyle(scale: 0.96))
                    }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .foldsTabBar()
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(band.title) {
                PlanHeaderCount(value: band.count.formatted(.number.locale(AppLanguage.current.locale)))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Le cœur posé sur une affiche, comme dans la galerie de l'app.
private struct LovedMark: View {
    var body: some View {
        Image(decorative: "ArtefactCoeur")
            .resizable()
            .scaledToFit()
            .frame(width: 14, height: 14)
            .shadow(color: Ink.ground.opacity(0.8), radius: 2)
            .padding(3)
    }
}

private extension GalleryTile {
    var isLoved: Bool {
        if case .film(let entry) = self { return entry.isLoved }
        return false
    }
}
