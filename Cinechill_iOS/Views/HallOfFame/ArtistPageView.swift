//
//  ArtistPageView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La page d'un artiste ouverte d'un portrait dans une fiche : un écran à part,
/// avec sa propre pile. On la referme et la fiche est telle qu'on l'a laissée.
struct PersonSheet: View {
    let person: CastPerson

    var body: some View {
        NavigationStack { ArtistPageView(person: person) }
    }
}

/// Un acteur ou un réalisateur : son portrait, où l'on en est de ses films, et
/// sa filmographie rangée par ce qu'il reste à voir.
///
/// - **La barre est la seule jauge.** Elle avance quand un film entre en
///   galerie, une série saison par saison.
/// - **Ranger sans ouvrir.** Chaque film porte « À voir » et « Vu ». Retirer un
///   film reste à sa fiche : c'est là que le cœur est demandé avant de partir.
///   Les séries s'ouvrent, puisqu'on range des saisons.
/// - **Une ligne ne change pas de place sous le doigt.** Les sections sont
///   celles de l'ouverture : un film marqué « Vu » reste où il est jusqu'à la
///   visite suivante, et l'on peut en cocher dix d'affilée.
///
/// Pas de mise à jour optimiste : le faisceau tourne dans la puce jusqu'à ce
/// que Firestore ait répondu.
struct ArtistPageView: View {
    let person: CastPerson

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var page: ArtistPage?
    @State private var failed = false
    /// La galerie au moment d'ouvrir, qui répartit les films en deux sections.
    @State private var seenAtOpening: Set<String>?
    @State private var asksRemoval = false
    /// Le nom est passé sous l'en-tête, qui le reprend.
    @State private var nameIsHidden = false

    private var hall: HallOfFameStore { .shared }
    private var entry: HallEntry? { hall.entry(person.id) }
    private let client = ArtistClient()

    var body: some View {
        VStack(spacing: 0) {
            PlanHeader(nameIsHidden ? person.name : "") {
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

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    identity
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 14)
                        .onGeometryChange(for: Bool.self) { proxy in
                            proxy.frame(in: .named("artiste")).maxY < 8
                        } action: { nameIsHidden = $0 }

                    if let page {
                        summary(page)
                        filmography(page)
                    } else if failed {
                        PlanEmptyState(
                            icon: .salle,
                            title: String(localized: "Impossible de charger ses films", bundle: .app),
                            message: String(localized: "Vérifie ta connexion, puis réessaie.", bundle: .app),
                            actionTitle: String(localized: "Réessayer", bundle: .app),
                            action: { Task { await load() } }
                        )
                        .padding(.horizontal, 34)
                        .padding(.top, 60)
                    } else {
                        CinechillSpinner(size: 26)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 70)
                            .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
                    }
                }
                .padding(.bottom, 36)
            }
            .coordinateSpace(name: "artiste")
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PlanGround().ignoresSafeArea() }
        .toolbar(.hidden, for: .navigationBar)
        .hallNotices()
        .sheet(isPresented: $asksRemoval) {
            if let entry { HallRemovalSheet(artist: entry.artist) }
        }
        .task { if page == nil { await load() } }
        .onChange(of: libraryStore.hasLoadedGalleryOnce) { _, _ in sortByGallery() }
    }

    // MARK: - Qui

    private var artist: HallArtist? { page?.artist ?? entry?.artist }

    private var identity: some View {
        // Aux tailles d'accessibilité le nom passe sous le portrait.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 18))
        // « Christopher McQuarrie », « Schwarzenegger » : un mot long se
        // coupait en deux à la taille courante.
        let longestWord = person.name.split(separator: " ").map(\.count).max() ?? 0

        return layout {
            HallPortrait(
                name: person.name,
                profilePath: artist?.profilePath ?? person.profilePath,
                hasGoldFrame: entry?.hasGoldFrame ?? false
            )
            .frame(width: 132)

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: person.name)
                    .planTitle(longestWord > 11 ? 24 : 30)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(4)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if let artist {
                    Text(artist.job)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Où on en est

    private func summary(_ page: ArtistPage) -> some View {
        let progress = ArtistProgress(page.counted, in: libraryStore.galleryIDs)
        let isBusy = hall.inFlight.contains(person.id)

        return VStack(alignment: .leading, spacing: 10) {
            if progress.total > 0 {
                Text(verbatim: progress.text)
                    .planFont(15, weight: .semibold)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Ink.ink)
                HallBar(fraction: progress.fraction)
                if let next = nextStep(progress) {
                    Text(next)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if entry != nil {
                PlanSecondaryButton(title: String(localized: "Dans mon hall of fame", bundle: .app)) {
                    asksRemoval = true
                }
                .accessibilityHint(String(localized: "Pour le retirer", bundle: .app))
                .padding(.top, 10)
            } else {
                PlanButton(
                    title: String(localized: "Ajouter à mon hall of fame", bundle: .app),
                    isLoading: isBusy,
                    height: Metrics.buttonSecondary
                ) {
                    hall.add(page.artist, library: libraryStore)
                }
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 24)
    }

    /// Ce qu'il reste à voir, seulement quand la fin est proche : « Encore 88
    /// films » ne donne envie à personne.
    private func nextStep(_ progress: ArtistProgress) -> String? {
        if progress.isComplete {
            return progress.hasSeries
                ? String(localized: "Tu as vu tous ses titres.", bundle: .app)
                : String(localized: "Tu as vu tous ses films.", bundle: .app)
        }
        if entry?.hasGoldFrame == true { return String(localized: "Un nouveau film est sorti.", bundle: .app) }
        switch (progress.left, progress.hasSeries) {
        case (1, false): return String(localized: "Encore 1 film pour tous les voir.", bundle: .app)
        case (1, true): return String(localized: "Encore 1 titre pour tous les voir.", bundle: .app)
        case (2 ... 3, false): return String(localized: "Encore \(progress.left) films pour tous les voir.", bundle: .app)
        case (2 ... 3, true): return String(localized: "Encore \(progress.left) titres pour tous les voir.", bundle: .app)
        default: return nil
        }
    }

    // MARK: - Ses films

    @ViewBuilder
    private func filmography(_ page: ArtistPage) -> some View {
        let seen = seenAtOpening ?? []
        let counted = page.credits.filter { $0.standing == .counted }
        // Le plus proche d'abord : la liste du serveur va du plus récent au
        // plus ancien.
        let upcoming = Array(page.credits.filter { $0.standing == .upcoming }.reversed())
        let others = page.credits.filter { $0.standing == .other }

        section(String(localized: "À venir", bundle: .app), upcoming)
        section(String(localized: "Pas encore vus", bundle: .app), counted.filter { $0.title.fraction(in: seen) < 1 })
        section(String(localized: "Vus", bundle: .app), counted.filter { $0.title.fraction(in: seen) >= 1 })
        section(
            String(localized: "Autres titres", bundle: .app), others,
            note: String(localized: "Documentaires, courts métrages et petits rôles. Ils ne comptent pas dans le total.", bundle: .app)
        )

        if page.credits.isEmpty {
            Text("On ne trouve aucun film ni aucune série de cette personne.", bundle: .app)
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 30)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ credits: [ArtistCredit], note: String? = nil) -> some View {
        if !credits.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .planTitle(20)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)
                if let note {
                    Text(note)
                        .planFont(12.5)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 32)
            .padding(.bottom, 8)

            ForEach(credits) { credit in
                ArtistCreditRow(credit: credit)
                PlanEdge().padding(.horizontal, Metrics.margin)
            }
        }
    }

    // MARK: - Chargement

    private func load() async {
        failed = false
        do {
            #if DEBUG
            let loaded = if let fixture = DebugFixtures.artistPage(person) { fixture } else { try await client.page(id: person.id) }
            #else
            let loaded = try await client.page(id: person.id)
            #endif
            sortByGallery()
            page = loaded
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }

    private func sortByGallery() {
        if libraryStore.hasLoadedGalleryOnce { seenAtOpening = libraryStore.galleryIDs }
    }
}

// MARK: - Une ligne

/// Un titre : l'affiche, son nom, l'année et le rôle. Le tap ouvre la fiche ;
/// les puces, à droite, rangent le film sans l'ouvrir.
private struct ArtistCreditRow: View {
    let credit: ArtistCredit

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var item: MediaItem { credit.item }

    var body: some View {
        // Aux tailles d'accessibilité, les puces passent sous le titre : à
        // côté, elles ne lui laissaient que quelques lettres par ligne.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                link
                if item.mediaType == .movie {
                    actions.padding(.leading, Metrics.margin + 40 + 12)
                }
            }
            .padding(.bottom, 10)
        } else {
            HStack(spacing: 8) {
                link
                if item.mediaType == .movie {
                    actions.padding(.trailing, Metrics.margin)
                }
            }
        }
    }

    private var link: some View {
        NavigationLink(destination: ItemDetailView(item: item)) {
            HStack(spacing: 12) {
                PosterTile(posterPath: item.posterPath, title: item.title, width: 40)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.title)
                        .planFont(13.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        // Trois lignes : sur un iPhone SE, les deux puces ne
                        // laissent au titre qu'une centaine de points.
                        .lineLimit(3)
                    Text(verbatim: subtitle)
                        .planFont(11)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(2)
                }
                .multilineTextAlignment(.leading)

                Spacer(minLength: 0)
            }
            .padding(.leading, Metrics.margin)
            .padding(.trailing, item.mediaType == .movie ? 0 : Metrics.margin)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .accessibilityElement(children: .combine)
    }

    /// « 2010 · Anna », « Au cinéma le 16 déc. », « 2014 · 2 saisons vues sur 4 ».
    private var subtitle: String {
        if credit.standing == .upcoming {
            guard let date = item.releaseDate, !date.isEmpty else {
                return String(localized: "Date inconnue", bundle: .app)
            }
            guard credit.hasFrenchDate else {
                return String(localized: "Prévu le \(TVDate.releaseDay(date))", bundle: .app)
            }
            return ArtistRelease(item: item, inTheaters: credit.inTheaters, isOut: false).text
        }
        var parts = [item.displayYear]
        if item.mediaType == .tv, credit.seasons > 0 {
            let seen = credit.title.entryIDs.count(where: libraryStore.galleryIDs.contains)
            parts.append(credit.seasons == 1
                ? String(localized: "1 saison", bundle: .app)
                : seen == 0
                ? String(localized: "\(credit.seasons) saisons", bundle: .app)
                : String(localized: "\(seen) saisons vues sur \(credit.seasons)", bundle: .app))
        }
        if let character = credit.character, !character.isEmpty { parts.append(character) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Les puces

    private var status: LibraryStore.MediaStatus {
        if libraryStore.isInGallery(item) { return .seen }
        if libraryStore.isInWatchlist(item) { return .toWatch }
        return .none
    }

    /// Un film vu n'affiche que « Vu », un film à venir que « À voir ».
    private var actions: some View {
        let pending = libraryStore.pendingStatus(for: item)
        let isWaiting = pending != nil

        return HStack(spacing: 6) {
            if status != .seen {
                WaitingChip(
                    title: String(localized: "À voir", bundle: .app),
                    isOn: status == .toWatch,
                    isWaiting: pending == .toWatch
                ) {
                    libraryStore.addToWatchlist(item)
                }
                .disabled(isWaiting)
            }
            if credit.standing != .upcoming || status == .seen {
                WaitingChip(
                    title: String(localized: "Vu", bundle: .app),
                    isOn: status == .seen,
                    isWaiting: pending == .seen
                ) {
                    libraryStore.addToGallery(item)
                }
                .disabled(isWaiting)
            }
        }
        .fixedSize()
    }
}

/// La puce de `PlanChip`, avec l'attente en plus : le faisceau prend la place
/// du mot sans changer la largeur, pour que la ligne ne bouge pas. Une puce
/// allumée dit un état acquis, et ne se retape pas.
struct WaitingChip: View {
    let title: String
    let isOn: Bool
    let isWaiting: Bool
    let action: () -> Void

    var body: some View {
        Button {
            // VoiceOver active une puce allumée malgré `allowsHitTesting`.
            guard !isOn, !isWaiting else { return }
            action()
        } label: {
            Text(title)
                .planFont(12.5, weight: isOn ? .semibold : .regular)
                .lineLimit(1)
                .opacity(isWaiting ? 0 : 1)
                .overlay {
                    if isWaiting {
                        CinechillSpinner(size: 12, tint: isOn ? .onPaper : .brand)
                    }
                }
                .foregroundStyle(isOn ? Ink.ground : Ink.ink2)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ink)
                    } else {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .strokeBorder(Ink.ruleSet, lineWidth: 1)
                    }
                }
                // Même agrandissement de la cible que `PlanChip` : la boîte
                // dessinée ne fait que 31 pt de haut.
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .padding(.vertical, -7)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .allowsHitTesting(!isOn)
        .fixedSize()
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityValue(isWaiting ? String(localized: "Enregistrement…", bundle: .app) : "")
    }
}
