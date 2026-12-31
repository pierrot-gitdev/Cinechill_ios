//
//  HallOfFameView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Mon hall of fame en entier : ceux qui y sont, avec leurs sorties, et ceux
/// qui vont y entrer.
struct HallOfFameView: View {
    private enum Tab: CaseIterable { case entered, soon }

    /// Un film à venir ou sorti, et l'artiste par qui il arrive.
    private struct Release: Identifiable {
        let release: ArtistRelease
        let artist: HallArtist
        var id: String { release.id }
    }

    @EnvironmentObject private var libraryStore: LibraryStore
    @State private var tab: Tab = .entered
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var hall: HallOfFameStore { .shared }

    @Environment(\.horizontalSizeClass) private var widthClass
    private var columns: [GridItem] {
        GridItem.posters(widthClass, count: 2, minimum: 190, spacing: 14, alignment: .top)
    }

    var body: some View {
        ScrollView {
            // Pas de pile paresseuse autour des sections : la grille l'est déjà.
            VStack(alignment: .leading, spacing: 0) {
                let soon = hall.soon(in: libraryStore.galleryIDs)
                // La roue seulement quand il n'y a rien à montrer : une relecture
                // remplaçait « Bientôt » par elle.
                if !hall.entries.isEmpty || !soon.isEmpty || (hall.phase == .loaded && !hall.isFilling) {
                    tabs(soon: soon.count)
                    if hall.isFilling { HallFillingNote().padding(.bottom, 22) }
                    switch tab {
                    case .entered:
                        if !hall.entries.isEmpty {
                            releases
                            artists
                        } else if !hall.isFilling {
                            empty
                        }
                    case .soon: upNext(soon)
                    }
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
            .foldsTabBar()
            .wideColumn(Wide.page)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(String(localized: "Mon hall of fame", bundle: .app)) {
                NavigationLink { SearchView(scope: .artists) } label: {
                    CinechillHallIconView(.chercher)
                        .frame(width: 18, height: 18)
                        .foregroundStyle(Ink.ink2)
                        .frame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .accessibilityLabel(String(localized: "Chercher un acteur ou un réalisateur", bundle: .app))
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
            Color.clear.frame(height: 22)
        }
        if !next.isEmpty {
            sectionTitle(next.count == 1
                         ? String(localized: "Prochaine sortie", bundle: .app)
                         : String(localized: "Prochaines sorties", bundle: .app))
            ForEach(next.prefix(5)) { releaseRow($0) }
            Color.clear.frame(height: 22)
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
        // Sans sortie au-dessus, la grille n'a pas besoin de titre.
        if hall.entries.contains(where: { $0.nextRelease != nil || $0.unseenRelease(in: library) != nil }) {
            sectionTitle(String(localized: "Tes artistes", bundle: .app))
        }
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(hall.ranked(in: library)) { entry in
                NavigationLink { ArtistPageView(person: CastPerson(entry.artist)) } label: {
                    portrait(entry, library: library)
                }
                .buttonStyle(PressableScaleStyle(scale: 0.97))
            }
        }
    }

    private func portrait(_ entry: HallEntry, library: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HallPortrait(entry.artist)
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
                        .padding(1)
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
        VStack(alignment: .leading, spacing: 22) {
            Text("Quand tu as vu la moitié des films d'un acteur ou d'un réalisateur, son portrait s'affiche ici.", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink2)
            NavigationLink { SearchView(scope: .artists) } label: {
                Text("Chercher un acteur ou un réalisateur", bundle: .app)
                    .planFont(15, weight: .semibold)
                    .foregroundStyle(Ink.ground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: Metrics.button)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            }
            .buttonStyle(PressableScaleStyle(scale: 0.985))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Bientôt

    @ViewBuilder
    private func upNext(_ people: [NearArtist]) -> some View {
        // « Personne » ne se dit qu'une fois le compte fini.
        if !people.isEmpty || !hall.isFilling {
            Text(people.isEmpty
                 ? String(localized: "Personne pour l'instant. Un artiste s'affiche ici quand il te manque 3 films au plus.", bundle: .app)
                 : String(localized: "Il te manque 3 films au plus pour chacun.", bundle: .app))
                .planFont(14)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
        }
        ForEach(people) { person in
            ArtistRow(artist: person.artist, titles: person.titles)
            if person.id != people.last?.id { PlanEdge() }
        }
    }

    // MARK: - Les onglets

    private func tabs(soon: Int) -> some View {
        // Aux tailles d'accessibilité, deux moitiés ne tiennent plus côte à côte.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            tabButton(.entered, String(localized: "Entrés · \(hall.entries.count)", bundle: .app))
            tabButton(.soon, String(localized: "Bientôt · \(soon)", bundle: .app))
        }
        .background(alignment: .bottom) { PlanEdge() }
        .padding(.top, 8)
        .padding(.bottom, 22)
    }

    private func tabButton(_ target: Tab, _ title: String) -> some View {
        let isOn = tab == target
        return Button { tab = target } label: {
            Text(verbatim: title)
                .planFont(15, weight: isOn ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(isOn ? Ink.paper : Ink.ink2)
                .frame(maxWidth: .infinity, minHeight: Metrics.control)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(isOn ? Ink.paper : .clear).frame(height: 2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .planTitle(21)
            .foregroundStyle(Ink.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 6)
            .padding(.bottom, 12)
    }
}
