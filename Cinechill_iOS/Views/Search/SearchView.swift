//
//  SearchView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La recherche : un film, une série, un artiste, ou quelqu'un.
///
/// On y arrive par la loupe de l'en-tête, sur les cinq onglets, et elle
/// s'empile dans la navigation de l'onglet en cours. Une fiche ouverte depuis
/// un résultat s'empile par-dessus ; au retour, la requête et la position dans
/// la liste sont intactes. « Annuler » ramène à l'onglet.
///
/// Sans titre, trois filtres (date, genre, pays) mènent à une grille
/// d'affiches : on reconnaît une affiche quand le nom échappe. Dès qu'un titre
/// est tapé, la liste revient, filtrée elle aussi.
///
/// Pas d'animation propre : on ouvre cet écran plusieurs fois par jour, la
/// poussée du système suffit, et les résultats changent à chaque frappe sans
/// transition.
struct SearchView: View {
    @EnvironmentObject private var socialStore: SocialStore
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var model: SearchViewModel
    @State private var openedItem: MediaItem?
    @State private var openedProfile: PublicProfile?
    /// Les suivis qui ont échoué : un mot sous le champ, puis rien.
    @State private var followFailure: String?
    /// Le profil qu'on voulait suivre sans avoir encore de pseudo.
    @State private var handleGate: PublicProfile?
    /// Le filtre dont la feuille est ouverte.
    @State private var openedFilter: SearchFilterKind?
    @ScaledMetric(relativeTo: .caption) private var recentWidth: CGFloat = 68

    @Environment(\.horizontalSizeClass) private var widthClass
    private var columns: [GridItem] { GridItem.posters(widthClass, alignment: .top) }

    init(scope: SearchScope = .films) {
        _model = State(initialValue: SearchViewModel(scope: scope))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            scopeBar
            if model.scope.mediaType != nil {
                SearchFilterBar(filters: model.filters) { kind in
                    // Le champ rend le clavier : au retour de la feuille, c'est
                    // la grille qu'on veut voir.
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                    )
                    openedFilter = kind
                }
            }
            if let message = visibleFailure {
                failureLine(message)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
            // Une autre liste repart du haut. Au retour d'une fiche, rien n'a
            // changé et la position reste.
            .id("\(model.scope)-\(model.isBrowsing ? model.browser.generation : 0)")
        }
        .wideColumn(Wide.page)
        .background(PlanGround())
        .hallNotices()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openedItem) { item in
            ItemDetailView(item: item)
        }
        .navigationDestination(item: $openedProfile) { profile in
            PublicProfileView(profile: profile)
        }
        .sheet(item: $handleGate) { profile in
            ClaimHandleSheet(onClaimed: { performFollow(profile) })
                .environmentObject(socialStore)
        }
        .sheet(item: $openedFilter) { kind in
            SearchFilterSheet(kind: kind, model: model)
        }
        .onChange(of: model.query) { _, _ in
            // Un `@` en tête ne cherche que des pseudos : la portée suit.
            model.followProfileQuery()
            model.search(store: socialStore)
            model.refreshBrowser()
        }
        .onChange(of: model.scope) { _, _ in
            model.refreshBrowser()
        }
        .task {
            await socialStore.loadFollowSuggestions()
        }
        .task(id: model.scope) {
            guard model.scope == .profiles else { return }
            await model.directory.loadIfNeeded(store: socialStore)
        }
        // Les noms s'affichent d'abord, leur compte suit. Huit : ce qu'un écran
        // montre.
        .task(id: model.artists.prefix(8).map(\.id)) {
            await HallOfFameStore.shared.loadCounts(model.artists.prefix(8).map(\.id))
        }
        // Bloqué depuis sa fiche, un profil quitte les résultats déjà affichés
        // au retour, sans relancer la recherche.
        .onChange(of: socialStore.blockedUIDs) { _, blocked in
            model.removeProfiles(in: blocked)
        }
    }

    // MARK: - Le haut

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            HallSearchField(
                placeholder: String(localized: "Film, série, acteur, réalisateur", bundle: .app),
                text: $model.query,
                isBusy: model.isSearching || (model.isBrowsing && model.browser.isLoading),
                focusesOnAppear: true
            )

            Button {
                dismiss()
            } label: {
                Text("Annuler", bundle: .app)
                    .planFont(15)
                    .foregroundStyle(Ink.ink)
                    .frame(minHeight: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle())
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
    }

    private var scopeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases, id: \.self) { scope in
                    PlanChip(title: scope.title, isOn: model.scope == scope) {
                        model.choose(scope)
                    }
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    // MARK: - Le contenu

    @ViewBuilder
    private var content: some View {
        if model.isBrowsing, let type = model.scope.mediaType {
            browsed(type)
        } else if model.isQueryTooShort {
            idle
        } else if model.count(for: model.scope) == 0, let error = model.currentError {
            unavailable(error)
        } else if model.showsNoResults {
            noResults
        } else {
            results
        }
    }

    /// Avant de taper : ce qu'on a ouvert récemment, et pour Profils, tout le
    /// monde.
    @ViewBuilder
    private var idle: some View {
        // Un profil bloqué ne revient pas par les recherches récentes.
        let recents = model.recents(for: model.scope).filter { recent in
            if case .profile(let profile) = recent { return !socialStore.isBlocked(profile.profile.id) }
            return true
        }

        switch model.scope {
        case .films:
            hint(String(localized: "Si tu n'as plus le titre du film, choisis une date, un genre ou un pays.", bundle: .app))
        case .series:
            hint(String(localized: "Si tu n'as plus le titre de la série, choisis une date, un genre ou un pays.", bundle: .app))
        case .artists:
            artistsIdle
        case .profiles:
            EmptyView()
        }

        if !recents.isEmpty {
            sectionHeader(String(localized: "Récents", bundle: .app)) {
                SearchTextLink(title: String(localized: "Effacer", bundle: .app)) { model.clearRecents() }
            }
            if model.scope == .profiles {
                recentProfiles(recents)
            } else {
                ForEach(recents) { recent in
                    switch recent {
                    case .title(let title): titleRow(title.item)
                    case .artist(let stored): artistRow(stored.artist)
                    case .profile: EmptyView()
                    }
                }
            }
        }

        if model.scope == .profiles { everyone(hasRecents: !recents.isEmpty) }
    }

    /// Avant de taper un nom : ceux qui vont entrer, puis ceux qui y sont.
    @ViewBuilder
    private var artistsIdle: some View {
        let hall = HallOfFameStore.shared
        let soon = hall.soon(in: libraryStore.galleryIDs)
        hint(String(localized: "Tape le nom d'un acteur ou d'un réalisateur.", bundle: .app))
            .task(id: libraryStore.hasLoadedGalleryOnce) { await hall.loadIfNeeded(libraryStore) }
        if !soon.isEmpty {
            sectionHeader(String(localized: "Bientôt dans ton hall of fame", bundle: .app))
            ForEach(soon.prefix(10)) { person in
                artistRow(person.artist, titles: person.titles)
            }
        }
        if !hall.entries.isEmpty {
            sectionHeader(String(localized: "Déjà dans ton hall of fame", bundle: .app))
            ForEach(hall.ranked(in: libraryStore.galleryIDs)) { entry in
                artistRow(entry.artist, titles: entry.titles)
            }
        }
    }

    private func artistRow(_ artist: HallArtist, titles: [CountedTitle]? = nil) -> some View {
        ArtistRow(
            artist: artist, titles: titles ?? HallOfFameStore.shared.titles(of: artist.id),
            onOpen: { model.recordOpened(artist) }
        )
        .padding(.horizontal, Metrics.margin)
    }

    /// Les personnes trouvées. Sous la première, les films qui la font
    /// reconnaître, et qu'on cherchait peut-être.
    private var artistResults: some View {
        ForEach(Array(model.artists.enumerated()), id: \.element.id) { index, result in
            ArtistRow(
                artist: result.artist,
                titles: HallOfFameStore.shared.titles(of: result.id),
                // Les affiches de la première ligne disent déjà ses films.
                fallback: index == 0 ? "" : result.knownFor.prefix(2).map(\.title).joined(separator: ", "),
                onOpen: { model.recordOpened(result.artist) }
            )
            .padding(.horizontal, 18)

            if index == 0, !result.knownFor.isEmpty {
                HStack(alignment: .top, spacing: Metrics.gutter) {
                    ForEach(result.knownFor.prefix(3)) { item in
                        posterButton(item).frame(maxWidth: 120)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
        }
    }

    /// Les profils récents tiennent sur une rangée : en lignes, ils
    /// repousseraient la liste complète sous le premier écran.
    private func recentProfiles(_ recents: [SearchRecent]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(recents) { recent in
                    if case .profile(let stored) = recent {
                        let profile = stored.profile
                        Button {
                            open(profile)
                        } label: {
                            VStack(spacing: 6) {
                                HallAvatar(
                                    seed: profile.id,
                                    initial: profile.initials,
                                    url: profile.avatarURL,
                                    size: 48
                                )
                                Text(profile.displayName.split(separator: " ").first.map(String.init) ?? profile.displayName)
                                    .planFont(12)
                                    .foregroundStyle(Ink.ink2)
                                    .lineLimit(1)
                            }
                            .frame(width: min(recentWidth, 120))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableScaleStyle())
                        .accessibilityLabel(profile.displayName)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 6)
    }

    /// Les profils à suivre, puis tous les autres, sans fin de page.
    ///
    /// Rien ne se dessine avant que les deux aient répondu : les profils à
    /// suivre, arrivés en second, pousseraient la liste sous le doigt.
    @ViewBuilder
    private func everyone(hasRecents: Bool) -> some View {
        let directory = model.directory
        let suggested = socialStore.followSuggestions
        let suggestedIDs = Set(suggested.map(\.id))
        let others = directory.profiles.filter {
            !suggestedIDs.contains($0.id) && !socialStore.isBlocked($0.id)
        }

        if !isEveryoneReady {
            HStack {
                Spacer()
                CinechillSpinner(size: 22)
                Spacer()
            }
            .padding(.top, 40)
        } else {
            if !suggested.isEmpty {
                sectionHeader(String(localized: "Profils à suivre", bundle: .app))
                ForEach(suggested) { suggestion in
                    profileRow(suggestion.profile, note: suggestion.reason)
                }
            }

            if let message = directory.errorMessage {
                HallEmptyState(
                    icon: .hall,
                    title: String(localized: "Liste indisponible", bundle: .app),
                    message: message,
                    actionTitle: String(localized: "Réessayer", bundle: .app),
                    action: { Task { await directory.loadIfNeeded(store: socialStore) } }
                )
                .padding(.top, 40)
            } else {
                if !others.isEmpty {
                    sectionHeader(String(localized: "Tous les profils", bundle: .app))
                    ForEach(others) { profileRow($0, note: nil) }
                }
                if directory.hasMore {
                    listEnd(page: directory.page, failed: directory.moreFailed) {
                        await directory.loadMore(store: socialStore)
                    }
                } else if !others.isEmpty || !suggested.isEmpty {
                    Text("Tu as vu tous les profils.", bundle: .app)
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 26)
                } else if !hasRecents {
                    hint(String(localized: "Tape un pseudo ou un nom pour retrouver quelqu'un que tu connais.", bundle: .app))
                }
            }
        }
    }

    private var isEveryoneReady: Bool {
        guard model.directory.hasLoaded || model.directory.errorMessage != nil else { return false }
        switch socialStore.followSuggestionsPhase {
        case .loaded, .failed: return true
        // Un rechargement ne doit pas effacer ce qui est déjà à l'écran.
        case .idle, .loading: return !socialStore.followSuggestions.isEmpty
        }
    }

    // MARK: - Les titres filtrés

    @ViewBuilder
    private func browsed(_ type: MediaType) -> some View {
        let browser = model.browser
        if let message = browser.errorMessage {
            HallEmptyState(
                icon: .chercher,
                title: String(localized: "Recherche indisponible", bundle: .app),
                message: message,
                actionTitle: String(localized: "Réessayer", bundle: .app),
                action: { browser.reload() }
            )
            .padding(.top, 40)
        } else if browser.total == 0 {
            nothingPasses(type)
        } else if browser.items.isEmpty {
            posterGrid { ForEach(0 ..< 9, id: \.self) { _ in SearchPosterPlaceholder() } }
                .padding(.top, 10)
                .accessibilityElement()
                .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
        } else {
            HStack {
                Text(browser.total.map { TitleCount.text($0, type) } ?? "")
                    .planFont(13, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                SearchTextLink(title: String(localized: "Retirer les filtres", bundle: .app)) { clearFilters() }
            }
            .frame(minHeight: Metrics.control)
            .padding(.horizontal, 18)

            if model.isQueryTooShort {
                posterGrid {
                    ForEach(browser.items) { posterButton($0) }
                }
            } else {
                ForEach(browser.items) { titleRow($0) }
            }

            if browser.hasMore {
                listEnd(page: browser.page, failed: browser.moreFailed) { browser.loadMore() }
            }
        }
    }

    private func posterGrid<Cells: View>(@ViewBuilder cells: () -> Cells) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) { cells() }
            .padding(.horizontal, 18)
    }

    private func posterButton(_ item: MediaItem) -> some View {
        Button {
            open(item)
        } label: {
            PosterCell(
                posterPath: item.posterPath,
                title: item.title,
                inGallery: libraryStore.isInGallery(item),
                inWatchlist: libraryStore.isInWatchlist(item),
                year: item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
            )
        }
        .buttonStyle(PressableScaleStyle(scale: 0.95))
    }

    /// Rien ne passe : chaque filtre dont le retrait rendrait quelque chose,
    /// avec ce qu'il rendrait.
    private func nothingPasses(_ type: MediaType) -> some View {
        let relaxed = model.browser.relaxed
        let query = model.trimmedQuery
        let title = if !model.isQueryTooShort {
            String(localized: "Aucun résultat pour « \(query) » avec ces filtres", bundle: .app)
        } else if type == .movie {
            String(localized: "Aucun film avec ces filtres", bundle: .app)
        } else {
            String(localized: "Aucune série avec ces filtres", bundle: .app)
        }
        return VStack(spacing: 0) {
            Text(title)
                .planTitle(21)
                .foregroundStyle(Ink.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(relaxed.isEmpty
                 ? String(localized: "Essaie avec moins de filtres.", bundle: .app)
                 : String(localized: "Retire un filtre pour élargir la recherche.", bundle: .app))
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.bottom, 20)

            if relaxed.isEmpty {
                PlanSecondaryButton(title: String(localized: "Retirer les filtres", bundle: .app)) { clearFilters() }
            } else {
                PlanEdge()
                ForEach(relaxed) { relaxedRow($0, type) }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 46)
    }

    private func relaxedRow(_ entry: RelaxedFilter, _ type: MediaType) -> some View {
        Button {
            model.updateFilters { $0.clear(entry.kind) }
        } label: {
            HStack(spacing: 12) {
                Text("Retirer \(model.filters.label(for: entry.kind) ?? entry.kind.title)", bundle: .app)
                    .planFont(14)
                    .foregroundStyle(Ink.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(TitleCount.text(entry.total, type))
                    .planFont(13)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
            }
            .frame(minHeight: 50)
            .overlay(alignment: .bottom) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func clearFilters() {
        model.updateFilters { $0 = TitleFilters() }
    }

    // MARK: - La fin de liste

    /// Atteinte, elle demande la suite. L'identité de la tâche est le numéro de
    /// page : si la page reçue ne remplit pas l'écran, la fin reste visible et
    /// redemande, là où `onAppear` ne se serait déclenché qu'une fois.
    @ViewBuilder
    private func listEnd(page: Int, failed: Bool, load: @escaping () async -> Void) -> some View {
        if failed {
            VStack(spacing: 0) {
                Text("La suite ne s'est pas chargée.", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
                    .multilineTextAlignment(.center)
                SearchTextLink(title: String(localized: "Réessayer", bundle: .app)) {
                    Task { await load() }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 20)
        } else {
            CinechillSpinner(size: 22)
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
                .task(id: page) { await load() }
        }
    }

    @ViewBuilder
    private var results: some View {
        switch model.scope {
        case .films:
            ForEach(model.films) { titleRow($0) }
            moreTitles(.movie)
        case .series:
            ForEach(model.series) { titleRow($0) }
            moreTitles(.tv)
        case .artists:
            artistResults
        case .profiles:
            ForEach(model.profiles) { profileRow($0, note: nil) }
        }
    }

    /// La suite d'une recherche, sauf si la frappe l'a déjà remplacée.
    @ViewBuilder
    private func moreTitles(_ type: MediaType) -> some View {
        let paging = model.titlePaging
        if paging.more.contains(type), model.isSettled {
            listEnd(page: paging.page(of: type), failed: paging.failed.contains(type)) {
                await model.loadMoreTitles(type)
            }
        }
    }

    private var noResults: some View {
        let query = model.settledQuery
        let alternative = model.alternativeScope
        let (title, message) = switch model.scope {
        case .films, .series:
            (String(localized: "Aucun résultat pour « \(query) »", bundle: .app),
             String(localized: "Vérifie l'orthographe ou essaie le titre original.", bundle: .app))
        case .artists:
            (String(localized: "Personne ne s'appelle « \(query) »", bundle: .app),
             String(localized: "Vérifie l'orthographe, ou essaie seulement son nom de famille.", bundle: .app))
        case .profiles:
            (String(localized: "Aucun profil pour « \(query) »", bundle: .app),
             String(localized: "Vérifie l'orthographe, ou invite cette personne à rejoindre Cinechill.", bundle: .app))
        }
        return HallEmptyState(
            icon: .chercher,
            title: title,
            message: message,
            actionTitle: alternative.map { alternativeTitle($0, count: model.count(for: $0)) },
            action: alternative.map { scope in { model.choose(scope) } }
        )
        .padding(.top, 40)
    }

    /// « Voir les 3 séries » : ce que l'autre portée a trouvé, chiffré.
    private func alternativeTitle(_ scope: SearchScope, count: Int) -> String {
        switch scope {
        case .films: String(localized: "Voir les \(count) films", bundle: .app)
        case .series: String(localized: "Voir les \(count) séries", bundle: .app)
        case .artists: count == 1
            ? String(localized: "Voir l'artiste", bundle: .app)
            : String(localized: "Voir les \(count) artistes", bundle: .app)
        case .profiles: String(localized: "Voir les \(count) profils", bundle: .app)
        }
    }

    private func unavailable(_ message: String) -> some View {
        HallEmptyState(
            icon: .chercher,
            title: String(localized: "Recherche indisponible", bundle: .app),
            message: message,
            actionTitle: String(localized: "Réessayer", bundle: .app),
            action: { model.search(store: socialStore) }
        )
        .padding(.top, 40)
    }

    /// L'échec qui s'affiche sous le champ : celui de la portée en cours, quand
    /// il reste des résultats plus anciens à montrer, ou celui d'un suivi.
    private var visibleFailure: String? {
        if model.isBrowsing { return nil }
        if !model.isQueryTooShort, let error = model.currentError, model.count(for: model.scope) > 0 {
            return error
        }
        return followFailure
    }

    private func failureLine(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            PlanLight(tint: Ink.warn)
            Text(message)
                .planFont(12.5)
                .foregroundStyle(Ink.warn)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if followFailure == nil {
                Button {
                    model.search(store: socialStore)
                } label: {
                    Text("Réessayer", bundle: .app)
                        .planFont(12.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .underline()
                        .fixedSize()
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle())
                .disabled(model.isSearching)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }

    // MARK: - Les lignes

    private func titleRow(_ item: MediaItem) -> some View {
        Button {
            open(item)
        } label: {
            SearchTitleRow(
                item: item,
                inGallery: libraryStore.isInGallery(item),
                inWatchlist: libraryStore.isInWatchlist(item)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
    }

    private func profileRow(_ profile: PublicProfile, note: String?) -> some View {
        Button {
            open(profile)
        } label: {
            HallProfileRow(
                profile: profile,
                note: note,
                isFollowing: socialStore.isFollowing(profile.id),
                isBusy: socialStore.followsInFlight.contains(profile.id),
                onToggleFollow: { toggleFollow(profile) }
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 3)
    }

    private func open(_ item: MediaItem) {
        model.recordOpened(item)
        openedItem = item
    }

    private func open(_ profile: PublicProfile) {
        model.recordOpened(profile)
        openedProfile = profile
    }

    /// Sans pseudo, le serveur refuse tout suivi : la feuille du pseudo
    /// s'ouvre d'abord, et le suivi part dès qu'il est pris.
    private func toggleFollow(_ profile: PublicProfile) {
        if socialStore.needsHandle(toFollow: profile.id) {
            handleGate = profile
            return
        }
        performFollow(profile)
    }

    private func performFollow(_ profile: PublicProfile) {
        followFailure = nil
        Task {
            guard await socialStore.toggleFollowTracked(uid: profile.id) else {
                Haptics.warning()
                followFailure = String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app)
                return
            }
        }
    }

    // MARK: - Petits éléments

    private func sectionHeader(_ title: String) -> some View {
        sectionHeader(title) { EmptyView() }
    }

    private func sectionHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center) {
            Text(title)
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: Metrics.control)
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .planFont(13.5)
            .foregroundStyle(Ink.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 18)
    }
}

/// Une ligne de film ou de série : la vignette, le titre sur deux lignes au
/// plus, puis « Film · 2019 · Vu ».
///
/// L'état dans la bibliothèque s'écrit en toutes lettres plutôt qu'avec le
/// point de lumière : une liste de résultats en compterait des dizaines, et la
/// règle n'en tolère que deux par écran.
struct SearchTitleRow: View {
    @ScaledMetric(relativeTo: .body) private var thumbWidth: CGFloat = 40
    let item: MediaItem
    let inGallery: Bool
    let inWatchlist: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PosterTile(posterPath: item.posterPath, title: item.title, width: min(thumbWidth, 64))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(meta)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(2)
            }
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.title), \(meta)"))
        .accessibilityAddTraits(.isButton)
    }

    /// Le format, l'année si on la connaît, les saisons d'une série, et ce que
    /// la bibliothèque en sait. Une année inconnue est omise, pas remplacée par
    /// un tiret qui resterait orphelin.
    private var meta: String {
        var parts = [item.mediaType == .tv
                     ? String(localized: "Série", bundle: .app)
                     : String(localized: "Film", bundle: .app)]
        if let date = item.releaseDate, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if item.mediaType == .tv, let seasons = item.seasonCount, seasons > 0 {
            parts.append(seasons == 1
                         ? String(localized: "1 saison", bundle: .app)
                         : String(localized: "\(seasons) saisons", bundle: .app))
        }
        if inGallery {
            parts.append(String(localized: "Vu", bundle: .app))
        } else if inWatchlist {
            parts.append(String(localized: "Dans ta watchlist", bundle: .app))
        }
        return parts.joined(separator: " · ")
    }
}

/// Une case de la grille pendant le premier chargement.
private struct SearchPosterPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .fill(Ink.ground3)
                .aspectRatio(2 / 3, contentMode: .fit)
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .fill(Ink.ground3)
                .frame(height: 10)
                .padding(.trailing, 28)
        }
        .opacity(isDim ? 0.45 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: isDim)
        .onAppear { isDim = !reduceMotion }
    }
}
