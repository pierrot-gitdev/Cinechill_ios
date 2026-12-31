//
//  HallOfFameSection.swift
//  Cinechill_iOS
//

import SwiftUI

/// « Mon hall of fame », sur le profil : trois portraits, et les trois artistes
/// les plus près d'entrer.
struct HallOfFameSection: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var hall: HallOfFameStore { .shared }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: Metrics.gutter, alignment: .top),
            count: dynamicTypeSize.isAccessibilitySize ? 2 : 3
        )
    }

    var body: some View {
        let soon = hall.soon(in: libraryStore.galleryIDs)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mon hall of fame", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !hall.entries.isEmpty || !soon.isEmpty {
                    NavigationLink { HallOfFameView() } label: {
                        Text("Tout voir", bundle: .app)
                            .planFont(12)
                            .foregroundStyle(Ink.ink2)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                            }
                            .contentShape(Rectangle().inset(by: -15))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !hall.entries.isEmpty {
                filled
            } else if hall.phase == .loaded && !hall.isFilling || !soon.isEmpty {
                note(String(localized: "Quand tu as vu la moitié des films d'un acteur ou d'un réalisateur, son portrait s'affiche ici.", bundle: .app))
                if soon.isEmpty { search }
            } else if hall.phase == .failed {
                VStack(alignment: .leading, spacing: 14) {
                    note(String(localized: "On n'a pas pu charger ton hall of fame.", bundle: .app))
                    PlanSecondaryButton(title: String(localized: "Réessayer", bundle: .app), height: Metrics.control) {
                        Task { await hall.load(libraryStore) }
                    }
                }
            } else {
                // Les portraits prennent leur place dès l'attente : sans elle,
                // les badges descendraient d'un écran sous le doigt.
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(0 ..< 3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ground3)
                            .aspectRatio(2 / 3, contentMode: .fit)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
            }

            if hall.isFilling { HallFillingNote() }

            if !soon.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bientôt", bundle: .app)
                        .planTitle(17)
                        .foregroundStyle(Ink.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(soon.prefix(3)) { person in
                        ArtistRow(artist: person.artist, titles: person.titles)
                    }
                }
                .padding(.top, 8)
            }
        }
        .task(id: libraryStore.hasLoadedGalleryOnce) { await hall.loadIfNeeded(libraryStore) }
    }

    private var filled: some View {
        let library = libraryStore.galleryIDs
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(hall.ranked(in: library).prefix(3)) { entry in
                NavigationLink {
                    ArtistPageView(person: CastPerson(entry.artist))
                } label: {
                    cell(entry, library: library)
                }
                .buttonStyle(PressableScaleStyle(scale: 0.96))
            }
        }
    }

    private func cell(_ entry: HallEntry, library: Set<String>) -> some View {
        let isNew = entry.unseenRelease(in: library) != nil
        return VStack(alignment: .leading, spacing: 3) {
            HallPortrait(entry.artist)
                .padding(.bottom, 5)
            Text(verbatim: entry.artist.name)
                .planFont(12, weight: .medium)
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
            Text(isNew
                 ? String(localized: "Nouveau film", bundle: .app)
                 : ArtistProgress(entry.titles, in: library).shortText)
                .planFont(11)
                .monospacedDigit()
                .foregroundStyle(isNew ? Ink.light : Ink.ink2)
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [
            entry.artist.name,
            ArtistProgress(entry.titles, in: library).text,
            isNew ? String(localized: "Nouveau film", bundle: .app) : nil,
        ].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
    }

    private var search: some View {
        NavigationLink { SearchView(scope: .artists) } label: {
            Text("Chercher un acteur ou un réalisateur", bundle: .app)
                .planFont(14.5, weight: .medium)
                .foregroundStyle(Ink.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: Metrics.buttonSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .strokeBorder(Ink.ruleSet, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .planFont(13)
            .foregroundStyle(Ink.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Le hall of fame de quelqu'un d'autre : des portraits et des noms, sans
/// chiffres.
struct PublicHallOfFame: View {
    let people: [CastPerson]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsAll = false
    private static let preview = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Son hall of fame", bundle: .app)
                .planTitle(21)
                .foregroundStyle(Ink.ink)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: Metrics.gutter, alignment: .top),
                    count: dynamicTypeSize.isAccessibilitySize ? 2 : 3
                ),
                alignment: .leading, spacing: 16
            ) {
                ForEach(showsAll ? people : Array(people.prefix(Self.preview))) { person in
                    NavigationLink { ArtistPageView(person: person) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HallPortrait(name: person.name, profilePath: person.profilePath)
                            Text(verbatim: person.name)
                                .planFont(12, weight: .medium)
                                .foregroundStyle(Ink.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.96))
                }
            }

            if !showsAll, people.count > Self.preview {
                PlanSecondaryButton(
                    title: String(localized: "Voir tout son hall of fame", bundle: .app),
                    height: Metrics.control
                ) {
                    showsAll = true
                }
            }
        }
    }
}

/// Le hall se remplit encore : ce qui est affiché est juste, mais pas complet.
struct HallFillingNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            CinechillSpinner(size: 16)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                .accessibilityHidden(true)
            Text("On compte encore tes films : d'autres artistes peuvent arriver.", bundle: .app)
                .planFont(13)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
