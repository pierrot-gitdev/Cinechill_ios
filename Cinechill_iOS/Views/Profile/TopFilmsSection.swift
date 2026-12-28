//
//  TopFilmsSection.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le top 10 d'un profil : trois grandes affiches avec leur titre, puis les
/// sept suivantes, plus petites. Les dix se voient sans rien faire défiler.
struct TopFilmsGrid: View {
    let films: [MediaItem]
    /// Chez soi, les places libres se montrent et mènent au choix.
    var showsFreeSlots = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Aux tailles d'accessibilité, une liste : sept affiches de front ne
        // laissaient plus lire leur rang.
        if dynamicTypeSize.isAccessibilitySize {
            list
        } else {
            VStack(spacing: 14) {
                podium
                if films.count > 3 || (showsFreeSlots && films.count == 3) { others }
            }
        }
    }

    private var podium: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(0 ..< 3, id: \.self) { index in
                if index < films.count {
                    link(films[index], rank: index + 1) {
                        VStack(alignment: .leading, spacing: 8) {
                            PosterFrame(posterPath: films[index].posterPath, title: films[index].title)
                            (Text(verbatim: "\(index + 1)  ").foregroundStyle(Ink.ink2)
                                + Text(verbatim: films[index].title).foregroundStyle(Ink.ink))
                                .planFont(13, weight: .medium)
                                .monospacedDigit()
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                } else if showsFreeSlots {
                    slot(rank: index + 1) { Text(verbatim: "\(index + 1)") }
                } else {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
            }
        }
    }

    private var others: some View {
        HStack(alignment: .top, spacing: 7) {
            ForEach(3 ..< TopFilmsStore.limit, id: \.self) { index in
                if index < films.count {
                    link(films[index], rank: index + 1) {
                        VStack(spacing: 5) {
                            PosterFrame(posterPath: films[index].posterPath, title: films[index].title)
                            Text(verbatim: "\(index + 1)")
                                .planFont(12)
                                .monospacedDigit()
                                .foregroundStyle(Ink.ink2)
                        }
                    }
                } else if showsFreeSlots, index == films.count {
                    slot(rank: index + 1) { Image(systemName: "plus") }
                } else {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(films.enumerated()), id: \.element.id) { index, film in
                link(film, rank: index + 1) {
                    HStack(spacing: 12) {
                        PosterTile(posterPath: film.posterPath, title: film.title, width: 56)
                        Text(verbatim: "\(index + 1). \(film.title)")
                            .planFont(13, weight: .medium)
                            .foregroundStyle(Ink.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func link<Label: View>(
        _ film: MediaItem, rank: Int, @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink { ItemDetailView(item: film) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            .frame(maxWidth: .infinity, alignment: .top)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(rank). \(film.title)"))
            .accessibilityAddTraits(.isButton)
    }

    private func slot<Mark: View>(rank: Int, @ViewBuilder mark: () -> Mark) -> some View {
        NavigationLink { TopFilmsPickerView() } label: {
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    mark()
                        .planFont(20, weight: .light)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(Ink.ink2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Choisir mon film numéro \(rank)", bundle: .app))
        .accessibilityAddTraits(.isButton)
    }
}

/// « Mon top 10 », sur le profil.
struct MyTopFilmsSection: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    private var top: TopFilmsStore { .shared }

    var body: some View {
        let films = top.films(in: libraryStore.galleryFilms)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mon top 10", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !films.isEmpty {
                    NavigationLink { TopFilmsEditView() } label: {
                        TopFilmsLink(title: String(localized: "Modifier", bundle: .app))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Modifier mon top 10", bundle: .app))
                }
            }

            if top.phase == .failed {
                note(String(localized: "On n'a pas pu charger ton top 10.", bundle: .app))
                PlanSecondaryButton(title: String(localized: "Réessayer", bundle: .app), height: Metrics.control) {
                    Task { await top.load() }
                }
            } else if top.phase != .loaded || !libraryStore.hasLoadedGalleryOnce {
                HStack(spacing: 12) {
                    ForEach(0 ..< 3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ground3)
                            .aspectRatio(2 / 3, contentMode: .fit)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
            } else if films.isEmpty {
                note(String(localized: "Choisis tes 10 films préférés. Tout le monde les voit sur ton profil.", bundle: .app))
                TopFilmsGrid(films: [], showsFreeSlots: true)
                NavigationLink { TopFilmsPickerView() } label: {
                    Text("Choisir mes films", bundle: .app)
                        .planFont(14.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: Metrics.buttonSecondary)
                        .overlay(
                            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                                .strokeBorder(Ink.ruleSet, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.985))
            } else {
                TopFilmsGrid(films: films, showsFreeSlots: true)
            }
        }
        .task { await top.loadIfNeeded() }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .planFont(13)
            .foregroundStyle(Ink.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// « Son top 10 », sur le profil de quelqu'un d'autre.
struct PublicTopFilms: View {
    let films: [MediaItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Son top 10", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink { PublicTopFilmsView(films: films) } label: {
                    TopFilmsLink(title: String(localized: "Tout voir", bundle: .app))
                }
                .buttonStyle(.plain)
            }
            TopFilmsGrid(films: films)
        }
    }
}

/// Son top 10 en liste, avec de quoi ranger chaque film sans l'ouvrir.
struct PublicTopFilmsView: View {
    let films: [MediaItem]

    @EnvironmentObject private var libraryStore: LibraryStore

    var body: some View {
        let seen = films.count { libraryStore.isInGallery($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: progress(seen))
                    .planFont(14)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
                    .padding(.bottom, 10)
                ForEach(Array(films.enumerated()), id: \.element.id) { index, film in
                    TopFilmRow(rank: index + 1, film: film)
                    if index < films.count - 1 { PlanEdge() }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 14)
            .padding(.bottom, 36)
            .wideColumn()
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) { PlanHeader(String(localized: "Son top 10", bundle: .app)) { EmptyView() } }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func progress(_ seen: Int) -> String {
        switch seen {
        case 0: String(localized: "Tu n'as encore vu aucun de ces films.", bundle: .app)
        case films.count: String(localized: "Tu as vu tous ces films.", bundle: .app)
        case 1: String(localized: "Tu as vu 1 film sur \(films.count).", bundle: .app)
        default: String(localized: "Tu as vu \(seen) films sur \(films.count).", bundle: .app)
        }
    }
}

private struct TopFilmRow: View {
    let rank: Int
    let film: MediaItem

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            NavigationLink { ItemDetailView(item: film) } label: {
                HStack(spacing: 12) {
                    TopFilmRank(rank)
                    PosterTile(posterPath: film.posterPath, title: film.title, width: 44)
                        .accessibilityHidden(true)
                    TopFilmTitle(film: film)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.98))
            .accessibilityElement(children: .combine)
            FilmStatusChips(item: film)
        }
        .padding(.vertical, 10)
    }
}

/// Le rang. Les trois premiers sont un cran plus clairs.
struct TopFilmRank: View {
    let rank: Int

    init(_ rank: Int) { self.rank = rank }

    var body: some View {
        Text(verbatim: "\(rank)")
            .planFont(16)
            .monospacedDigit()
            .foregroundStyle(rank <= 3 ? Ink.paper : Ink.ink2)
            .frame(minWidth: 20, alignment: .trailing)
            .fixedSize()
    }
}

struct TopFilmTitle: View {
    let film: MediaItem
    var isLoved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: film.title)
                .planFont(14.5, weight: .medium)
                .foregroundStyle(Ink.ink)
                .lineLimit(3)
            HStack(spacing: 6) {
                Text(verbatim: film.displayYear).monospacedDigit()
                if isLoved {
                    DetailHeartShape()
                        .fill(Color(hex: 0xC25562))
                        .frame(width: 10, height: 9)
                        .accessibilityHidden(true)
                }
            }
            .planFont(12.5)
            .foregroundStyle(Ink.ink2)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TopFilmsLink: View {
    let title: String

    var body: some View {
        Text(title)
            .planFont(12)
            .foregroundStyle(Ink.ink2)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
            }
            .contentShape(Rectangle().inset(by: -15))
    }
}
