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
            .libraryToasts()
    }
}

/// Un acteur ou un réalisateur : son portrait, où l'on en est de ses films, et
/// sa filmographie rangée par ce qu'il reste à voir.
///
/// - **Une seule barre.** Jusqu'à son entrée dans le hall, elle dit combien de
///   films il reste avant ; ensuite, la part de ses films vus. Elle avance quand
///   un film entre en galerie, une série saison par saison.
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
                .foldsTabBar()
                .wideColumn(760)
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
        .onChange(of: hall.phase) { _, phase in
            if phase == .loaded, let page { hall.watch(page, library: libraryStore.galleryIDs) }
        }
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
                profilePath: artist?.profilePath ?? person.profilePath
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

    /// Trois états : pas encore entré, dans le hall, retiré par choix. Un
    /// artiste de deux films n'entrera pas : on ne dit alors que le compte.
    private func summary(_ page: ArtistPage) -> some View {
        let progress = ArtistProgress(page.counted, in: libraryStore.galleryIDs)

        return VStack(alignment: .leading, spacing: 10) {
            if entry != nil {
                headline(String(localized: "Dans ton hall of fame", bundle: .app))
                HallBar(fraction: progress.fraction)
                legend(progress.text, progress.leftText)
                Button { asksRemoval = true } label: {
                    Text("Retirer de mon hall of fame", bundle: .app)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                        }
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle())
            } else if hall.hidden.contains(person.id) {
                headline(String(localized: "Tu as choisi de ne pas l'afficher dans ton hall of fame", bundle: .app))
                legend(progress.text, nil)
                PlanButton(
                    title: String(localized: "Remettre dans mon hall of fame", bundle: .app),
                    isLoading: hall.inFlight.contains(person.id),
                    height: Metrics.buttonSecondary
                ) {
                    hall.show(person.id)
                }
                .padding(.top, 8)
            } else if progress.canEnter, !progress.hasEarnedEntry {
                headline(progress.entryText)
                HallBar(fraction: progress.entryFraction)
                legend(String(localized: "\(progress.seen) sur \(progress.need)", bundle: .app), progress.totalText)
            } else if progress.total > 0 {
                headline(progress.text)
                if progress.canEnter { HallBar(fraction: progress.entryFraction) }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 24)
    }

    private func headline(_ text: String) -> some View {
        Text(verbatim: text)
            .planFont(15, weight: .semibold)
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Les deux bouts de la barre ; l'un sous l'autre quand le texte est
    /// agrandi.
    private func legend(_ leading: String, _ trailing: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(verbatim: leading)
                Spacer(minLength: 0)
                if let trailing { Text(verbatim: trailing) }
            }
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: leading)
                if let trailing { Text(verbatim: trailing) }
            }
        }
        .planFont(13)
        .monospacedDigit()
        .foregroundStyle(Ink.ink2)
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
        section(
            String(localized: "Pas encore vus", bundle: .app), counted.filter { $0.title.fraction(in: seen) < 1 },
            note: isWaitingForEntry(page)
                ? String(localized: "Tu en as déjà vu un ? Touche « Vu », il compte tout de suite.", bundle: .app)
                : nil
        )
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

    /// Il lui manque des films : on peut en cocher d'ici.
    private func isWaitingForEntry(_ page: ArtistPage) -> Bool {
        let progress = ArtistProgress(page.counted, in: libraryStore.galleryIDs)
        return entry == nil && !hall.hidden.contains(person.id) && progress.canEnter && !progress.hasEarnedEntry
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
            hall.watch(loaded, library: libraryStore.galleryIDs)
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
                    chips.padding(.leading, Metrics.margin + 40 + 12)
                }
            }
            .padding(.bottom, 10)
        } else {
            HStack(spacing: 8) {
                link
                if item.mediaType == .movie {
                    chips.padding(.trailing, Metrics.margin)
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

    private var chips: some View {
        FilmStatusChips(item: item, canBeSeen: credit.standing != .upcoming)
    }
}

/// « Vu » et « À voir », dans l'ordre des fiches, pour ranger un film depuis une liste sans l'ouvrir.
/// Un film vu n'affiche que « Vu », un film à venir que « À voir ».
///
/// Un « Vu » posé ici se retire en le retouchant, tant qu'on reste sur l'écran.
/// Plus tard, c'est à la fiche : elle prévient pour le cœur.
struct FilmStatusChips: View {
    let item: MediaItem
    var canBeSeen = true

    @EnvironmentObject private var libraryStore: LibraryStore
    @State private var wasMarkedHere = false

    private var status: LibraryStore.MediaStatus {
        if libraryStore.isInGallery(item) { return .seen }
        if libraryStore.isInWatchlist(item) { return .toWatch }
        return .none
    }

    var body: some View {
        let pending = libraryStore.pendingStatus(for: item)
        let isWaiting = pending != nil

        return HStack(spacing: 6) {
            if canBeSeen || status == .seen {
                WaitingChip(
                    title: String(localized: "Vu", bundle: .app),
                    isOn: status == .seen,
                    // Défait, le film repart : l'attente se lit sur la même puce.
                    isWaiting: pending == .seen || (status == .seen && isWaiting),
                    canUndo: wasMarkedHere
                ) {
                    if status == .seen {
                        wasMarkedHere = false
                        libraryStore.undoSeen(item)
                    } else {
                        wasMarkedHere = true
                        libraryStore.addToGallery(item)
                    }
                }
                .disabled(isWaiting)
            }
            // Marqué ici, « À voir » garde sa place vide : « Vu » glisserait sous
            // le doigt qui vient de le toucher et voudrait le défaire.
            if status != .seen || wasMarkedHere {
                WaitingChip(
                    title: String(localized: "À voir", bundle: .app),
                    isOn: status == .toWatch,
                    isWaiting: pending == .toWatch
                ) {
                    libraryStore.addToWatchlist(item)
                }
                .disabled(isWaiting || status == .seen)
                .opacity(status == .seen ? 0 : 1)
                .accessibilityHidden(status == .seen)
            }
        }
        .fixedSize()
    }
}

/// La puce de `PlanChip`, avec l'attente en plus : le faisceau prend la place
/// du mot sans changer la largeur, pour que la ligne ne bouge pas. Une puce
/// allumée dit un état acquis, et ne se retape que pour le défaire.
struct WaitingChip: View {
    let title: String
    let isOn: Bool
    let isWaiting: Bool
    var canUndo = false
    let action: () -> Void

    var body: some View {
        Button {
            // VoiceOver active une puce allumée malgré `allowsHitTesting`.
            guard !isOn || canUndo, !isWaiting else { return }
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
        .allowsHitTesting(!isOn || canUndo)
        .fixedSize()
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityValue(isWaiting ? String(localized: "Enregistrement…", bundle: .app) : "")
        .accessibilityHint(isOn && canUndo ? String(localized: "Touche pour le retirer", bundle: .app) : "")
    }
}
