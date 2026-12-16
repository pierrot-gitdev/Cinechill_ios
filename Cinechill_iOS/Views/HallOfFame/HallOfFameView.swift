//
//  HallOfFameView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Mon hall of fame en entier : les sorties, les portraits, et ceux qu'on
/// pourrait y mettre.
struct HallOfFameView: View {
    private enum Filter: CaseIterable {
        case all, directors, actors

        var title: String {
            switch self {
            case .all: String(localized: "Tous", bundle: .app)
            case .directors: String(localized: "Réalisateurs", bundle: .app)
            case .actors: String(localized: "Acteurs", bundle: .app)
            }
        }

        func keeps(_ role: ArtistRole) -> Bool {
            switch self {
            case .all: true
            case .directors: role == .director
            case .actors: role == .actor
            }
        }
    }

    /// Un film à venir ou sorti, et l'artiste par qui il arrive.
    private struct Release: Identifiable {
        let release: ArtistRelease
        let artist: HallArtist
        var id: String { release.id }
    }

    @EnvironmentObject private var libraryStore: LibraryStore
    @State private var filter: Filter = .all
    private var hall: HallOfFameStore { .shared }

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 2
    )

    var body: some View {
        ScrollView {
            // Pas de pile paresseuse autour des sections : la grille l'est déjà.
            VStack(alignment: .leading, spacing: 0) {
                if !hall.entries.isEmpty {
                    releases
                    artists
                    ArtistSuggestions()
                } else if hall.phase == .loaded {
                    empty
                    ArtistSuggestions()
                } else if hall.phase == .failed {
                    PlanEmptyState(
                        icon: .salle,
                        title: String(localized: "On n'a pas pu charger ton hall of fame.", bundle: .app),
                        message: String(localized: "Vérifie ta connexion, puis réessaie.", bundle: .app),
                        actionTitle: String(localized: "Réessayer", bundle: .app),
                        action: { Task { await hall.load(libraryStore) } }
                    )
                    .padding(.top, 90)
                } else {
                    CinechillSpinner(size: 26)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 120)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.bottom, 36)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(String(localized: "Mon hall of fame", bundle: .app)) {
                NavigationLink { SearchView(scope: .artists) } label: {
                    Image(systemName: "plus")
                        .planFont(18, weight: .light)
                        .foregroundStyle(Ink.ink)
                        .frame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .accessibilityLabel(String(localized: "Ajouter un acteur ou un réalisateur", bundle: .app))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hallNotices()
        .task(id: libraryStore.hasLoadedGalleryOnce) { await hall.loadIfNeeded(libraryStore) }
    }

    // MARK: - Les sorties

    /// Un même film peut venir de deux artistes du hall : il ne s'affiche
    /// qu'une fois.
    private func releases(where keep: (ArtistRelease) -> Bool) -> [Release] {
        var known: Set<String> = []
        return hall.entries
            .flatMap { entry in entry.releases.filter(keep).map { Release(release: $0, artist: entry.artist) } }
            .sorted { $0.release.date < $1.release.date }
            .filter { known.insert($0.id).inserted }
    }

    @ViewBuilder
    private var releases: some View {
        let library = libraryStore.galleryIDs
        let out = releases { $0.isOut && !library.contains($0.item.id) }
        let next = releases { !$0.isOut }

        if !out.isEmpty {
            sectionTitle(String(localized: "Vient de sortir", bundle: .app))
            ForEach(out.suffix(5).reversed()) { releaseRow($0) }
        }
        if !next.isEmpty {
            sectionTitle(next.count == 1
                         ? String(localized: "Prochaine sortie", bundle: .app)
                         : String(localized: "Prochaines sorties", bundle: .app))
            ForEach(next.prefix(5)) { releaseRow($0) }
        }
    }

    private func releaseRow(_ row: Release) -> some View {
        NavigationLink { ItemDetailView(item: row.release.item) } label: {
            HStack(spacing: 14) {
                PosterTile(posterPath: row.release.item.posterPath, title: row.release.item.title, width: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: row.release.item.title)
                        .planFont(14.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                    Text(verbatim: "\(row.artist.name) · \(row.release.text)")
                        .planFont(12)
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .overlay(alignment: .top) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Les portraits

    @ViewBuilder
    private var artists: some View {
        let library = libraryStore.galleryIDs
        let shown = hall.ranked(in: library).filter { filter.keeps($0.artist.role) }

        sectionTitle(String(localized: "Tes artistes", bundle: .app))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases, id: \.self) { option in
                    PlanChip(title: option.title, isOn: filter == option) { filter = option }
                }
            }
            .padding(.vertical, 7)
        }
        .scrollClipDisabled()
        .padding(.bottom, 10)

        if shown.isEmpty {
            Text(filter == .directors
                 ? String(localized: "Aucun réalisateur pour l'instant.", bundle: .app)
                 : String(localized: "Aucun acteur pour l'instant.", bundle: .app))
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .padding(.vertical, 24)
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(shown) { entry in
                    NavigationLink { ArtistPageView(person: CastPerson(entry.artist)) } label: {
                        portrait(entry, library: library)
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.97))
                }
            }
        }
    }

    private func portrait(_ entry: HallEntry, library: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HallPortrait(entry.artist, hasGoldFrame: entry.hasGoldFrame)
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: entry.artist.name)
                        .planTitle(18)
                        .foregroundStyle(Ink.paper)
                        .lineLimit(3)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // Le nom se lit sur n'importe quel portrait, même clair.
                        .padding(.top, 44)
                        .background(
                            LinearGradient(colors: [.clear, Ink.ground.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                        )
                        .padding(entry.hasGoldFrame ? 3 : 1)
                }
            Text(verbatim: ArtistProgress(entry.titles, in: library).text)
                .planFont(12)
                .monospacedDigit()
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ton hall of fame est vide", bundle: .app)
                .planTitle(24)
                .foregroundStyle(Ink.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Cherche un acteur ou un réalisateur. On te dira quand son prochain film sort.", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink2)
            NavigationLink { SearchView(scope: .artists) } label: {
                Text("Chercher quelqu'un", bundle: .app)
                    .planFont(15.5, weight: .semibold)
                    .foregroundStyle(Ink.ground)
                    .frame(maxWidth: .infinity, minHeight: Metrics.button)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            }
            .buttonStyle(PressableScaleStyle(scale: 0.985))
            .padding(.top, 12)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 44)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .planTitle(21)
            .foregroundStyle(Ink.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 28)
            .padding(.bottom, 12)
    }
}

/// « Tu regardes souvent leurs films » : ceux qui reviennent dans la galerie.
/// Rien ne s'affiche tant qu'il n'y a personne à proposer.
struct ArtistSuggestions: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    private var hall: HallOfFameStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !hall.suggestions.isEmpty {
                Text("Tu regardes souvent leurs films", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                    .padding(.bottom, 8)
                ForEach(hall.suggestions) { suggestion in
                    ArtistRow(
                        artist: suggestion.artist,
                        detail: "\(suggestion.artist.job) · \(ArtistProgress(suggestion.titles, in: libraryStore.galleryIDs).text)"
                    ) {
                        ArtistPageView(person: CastPerson(suggestion.artist))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            hall.pruneSuggestions()
            await hall.loadSuggestions()
        }
    }
}
