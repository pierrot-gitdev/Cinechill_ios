//
//  WatchlistView.swift
//  Cinechill_iOS
//

import Combine
import Network
import SwiftUI
import UIKit

/// La watchlist : un film proposé pour ce soir, puis tout le reste en rangées
/// d'affiches, à ranger et à filtrer comme on veut.
///
/// Un toucher ouvre la fiche. Vu, garder et retirer passent par l'appui long,
/// ou par la sélection pour plusieurs titres à la fois.
struct WatchlistView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Les tailles d'accessibilité élargissent les affiches plutôt que de tronquer les titres.
    private var isLargeType: Bool { typeSize.isAccessibilitySize }
    @Environment(\.horizontalSizeClass) private var widthClass
    private var isWide: Bool { widthClass.isWide }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: WatchlistViewModel
    @Binding var selectedTab: Int

    @EnvironmentObject private var authService: AuthService
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var profileStore: UserProfileStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(BadgesViewModel.self) private var badgesModel
    @Environment(MediaCatalog.self) private var catalog
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isSelectedTab) private var isSelectedTab

    /// La règle des 90 jours a été dite sur ce compte.
    static let ruleSeenKey = "watchlist.ruleSeen"
    @AppStorage(WatchlistView.ruleSeenKey) private var ruleSeen = false
    /// La phrase est à l'écran, jusqu'à ce qu'on quitte l'onglet.
    @State private var showsRule = false

    @State private var showProfile = false
    @State private var showPlatformSheet = false
    @State private var videoLink: VideoLinkRequest?
    /// Le numéro du presse-papiers quand il porte un lien web, nil sinon.
    @State private var copiedLinkStamp: Int?
    /// Le numéro du presse-papiers dont on a déjà proposé, collé ou écarté
    /// le lien : le bandeau ne revient qu'au prochain lien copié.
    @State private var handledLinkStamp: Int?
    /// Le film dont on veut voir la fiche, posé par un tap sur son affiche.
    @State private var opened: MediaItem?
    /// Le groupe ouvert en grand.
    @State private var openedGroup: String?
    /// La fiche ouverte depuis ce groupe.
    @State private var openedInGroup: MediaItem?
    /// Ce qu'une sélection n'a pas pu enregistrer.
    @State private var refused: Set<String> = []
    @State private var showSearch = false
    @State private var sheet: LibrarySheet?
    @State private var showBudget = false
    @State private var showAdd = false
    /// Ce qu'on a choisi derrière le « + » : ouvert une fois la feuille fermée.
    @State private var addSource: WatchlistAddSheet.Source?
    @State private var composerItem: MediaItem?
    @State private var outcome: SuggestionOutcome?
    @State private var confirmsRemoval = false
    /// La saison commencée qu'on retire : on demande si la série s'arrête.
    @State private var leaving: WatchlistEntry?
    /// Les titres gardés d'un même geste : un seul mot pour tous.
    @State private var renewalBatch: [String: Date] = [:]
    @State private var renewedCount: Int?

    var body: some View {
        NavigationStack {
            ZStack {
                PlanGround().ignoresSafeArea()

                // Avant le premier instantané, une liste vide n'est pas un
                // état vide : il clignotait au lancement d'un compte neuf.
                if libraryStore.watchlistItems.isEmpty && !libraryStore.hasLoadedWatchlistOnce {
                    CinechillSpinner(size: 26)
                } else if libraryStore.watchlistItems.isEmpty {
                    VStack(spacing: 0) {
                        if showsCopiedLink {
                            copiedLinkBanner
                                .padding(.horizontal, Metrics.margin)
                                .padding(.top, 12)
                        }
                        Spacer(minLength: 0)
                        emptyState.padding(.horizontal, 34)
                        Spacer(minLength: 0)
                    }
                } else {
                    content
                }
            }
            // Sur la page d'un groupe quand elle est ouverte : dessous, « Garder
            // 90 jours de plus » faisait disparaître le film sans un mot.
            .overlay(alignment: .top) { if openedGroup == nil { renewalToast } }
            .overlay(alignment: .bottom) { if openedGroup == nil { outcomeBanner } }
            .overlay(alignment: .bottom) { selectionBar }
            .safeAreaInset(edge: .top) {
                AppHeaderView(title: String(localized: "Watchlist", bundle: .app), onProfileTap: { showProfile = true })
            }
            .navigationBarHidden(true)
            .tabRoot()
            .navigationDestination(item: $opened) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(item: $openedGroup) { id in
                WatchlistGroupGrid(
                    groupID: id, model: model, columns: gridColumns,
                    tile: { item, group, open in tile(item, in: group, width: nil, open: open) },
                    opened: $openedInGroup
                )
                .overlay(alignment: .top) { renewalToast }
                .overlay(alignment: .bottom) { outcomeBanner }
            }
            .navigationDestination(isPresented: $showSearch) { SearchView() }
            .librarySheets(model, sheet: $sheet)
            .fullScreenCover(isPresented: $showProfile) {
                ProfileView(badgesModel: badgesModel)
                    .environmentObject(profileStore)
                    .environmentObject(libraryStore)
                    .environmentObject(authService)
                    .environmentObject(socialStore)
            }
            .fullScreenCover(item: $videoLink) { request in
                VideoLinkSheet(pastedText: request.pastedText, wallPosters: wallPosters)
            }
            .sheet(isPresented: $showPlatformSheet) {
                PlatformPickerSheet()
                    .environmentObject(libraryStore)
                    .environment(catalog)
            }
        }
        .sheet(isPresented: $showBudget) {
            LibraryChoiceSheet(title: String(localized: "Combien de temps ce soir ?", bundle: .app)) {
                model.budgetOptions
            }
        }
        .sheet(isPresented: $showAdd, onDismiss: openAddSource) {
            WatchlistAddSheet { addSource = $0 }
        }
        .sheet(item: $composerItem) { item in
            SuggestionComposerSheet(item: item) { result in
                guard !result.isSilent else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { outcome = result }
            }
            .environmentObject(socialStore)
        }
        .task(id: outcome) {
            guard outcome != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeOut(duration: 0.25)) { outcome = nil }
        }
        .alert(removalQuestion, isPresented: $confirmsRemoval) {
            Button(String(localized: "Retirer", bundle: .app), role: .destructive) { removeSelection() }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        }
        .asksBeforeLeavingSeries($leaving)
        .onAppear { prepareModel() }
        .task {
            await catalog.loadIfNeeded()
            await syncModel()
        }
        .onChange(of: libraryStore.watchlistItems) { _, _ in
            updateRule()
            // Plus rien à cocher : la barre d'onglets revient.
            if libraryStore.watchlistItems.isEmpty { model.stopSelecting() }
            Task { await syncModel() }
        }
        .onChange(of: isSelectedTab, initial: true) { _, isSelected in
            updateRule()
            if isSelected {
                Task { await syncModel() }
            } else {
                model.stopSelecting()
            }
        }
        .onChange(of: model.listRequest) { _, _ in
            opened = nil
            openedInGroup = nil
            openedGroup = nil
            showSearch = false
        }
        // Gardé depuis la fiche : elle le montre elle-même, et le mot passerait
        // derrière elle.
        .onChange(of: libraryStore.lastRenewal) { _, renewal in
            if let renewal, opened != nil || openedInGroup != nil || !isSelectedTab || renewalBatch[renewal.entry.id] != nil {
                libraryStore.acknowledgeRenewal(renewal.id)
            }
        }
        .onChange(of: isRenewingBatch) { _, isRenewing in
            if !isRenewing { finishRenewalBatch() }
        }
        .onChange(of: libraryStore.preferredPlatformIDs) { _, _ in Task { await syncModel() } }
        .onChange(of: catalog.platforms) { _, _ in Task { await syncModel() } }
        .onChange(of: catalog.genreNames) { _, _ in prepareModel() }
        .onChange(of: refused) { _, ids in
            if isSelectedTab { model.reselect(ids) }
            refused = []
        }
        // Le réseau revient pendant qu'on regarde la liste : ce qui manquait
        // se redemande.
        .task(id: isSelectedTab) {
            guard isSelectedTab else { return }
            for await path in NWPathMonitor() where path.status == .satisfied { await syncModel() }
        }
        .task { await checkPasteboard() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.refreshDay()
            Task { await syncModel() }
            Task { await checkPasteboard() }
        }
        // Minuit, l'app restée ouverte. iOS prévient depuis le fil qu'il veut.
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in
            model.refreshDay()
            Task { await syncModel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
            Task { await checkPasteboard() }
        }
    }

    /// Cachée, la liste se range sans rien demander au serveur : un film mis de
    /// côté depuis Découvrir y déclenchait une lecture de sa fiche, qu'on
    /// vienne la voir ou non.
    private func syncModel() async {
        guard isSelectedTab else {
            prepareModel()
            return
        }
        await model.update(
            entries: libraryStore.watchlistItems,
            preferredPlatformIDs: libraryStore.preferredPlatformIDs,
            platforms: catalog.platforms,
            genreNames: catalog.genreNames
        )
    }

    private func prepareModel() {
        model.prepare(
            entries: libraryStore.watchlistItems,
            preferredPlatformIDs: libraryStore.preferredPlatformIDs,
            platforms: catalog.platforms,
            genreNames: catalog.genreNames
        )
    }

    // MARK: - Le délai

    /// La règle se dit une fois, la première fois qu'un délai s'affiche. Elle
    /// reste le temps de la visite et ne revient pas.
    private func updateRule() {
        guard isSelectedTab else {
            showsRule = false
            return
        }
        guard !ruleSeen, libraryStore.watchlistItems.contains(where: { $0.expiresAt != nil }) else { return }
        showsRule = true
        ruleSeen = true
    }

    private var ruleNote: some View {
        Text("Un film reste 90 jours dans ta watchlist, sauf si tu choisis de le garder.", bundle: .app)
            .planFont(12.5)
            .foregroundStyle(Ink.ink2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 12)
            .padding(.bottom, 8)
    }

    @ViewBuilder
    private var outcomeBanner: some View {
        if let outcome { SuggestionOutcomeBanner(outcome: outcome) }
    }

    /// Le film gardé quitte « Ils partent bientôt » : le mot dit qu'il est
    /// toujours là, et pour combien de temps.
    @ViewBuilder
    private var renewalToast: some View {
        if let renewedCount {
            let title = String(localized: "\(renewedCount) titres", bundle: .app)
            let outcome = String(localized: "Encore \(WatchlistExpiry.lifetimeDays) jours", bundle: .app)
            PlanToast(title: title, destination: outcome, isAcquired: false) { self.renewedCount = nil }
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 10)
                .task { AccessibilityNotification.Announcement("\(title). \(outcome)").post() }
        } else if let renewal = libraryStore.lastRenewal, renewalBatch[renewal.entry.id] == nil {
            let outcome = renewal.alreadySeen
                ? String(localized: "Vu, dans ta galerie", bundle: .app)
                : renewal.entry.expiry()?.label ?? String(localized: "Dans ta watchlist", bundle: .app)
            PlanToast(
                title: renewal.entry.title,
                destination: outcome,
                isAcquired: renewal.alreadySeen
            ) {
                libraryStore.acknowledgeRenewal(renewal.id)
            }
            .id(renewal.id)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 10)
            .task(id: renewal.id) {
                // Le toast ne s'annonce pas lui-même.
                AccessibilityNotification.Announcement("\(renewal.entry.title). \(outcome)").post()
            }
        }
    }

    private var isRenewingBatch: Bool {
        !renewalBatch.isEmpty
            && libraryStore.watchlistItems.contains { renewalBatch[$0.id] != nil && libraryStore.isRenewing($0) }
    }

    /// On compte ce que le serveur a vraiment gardé : une écriture refusée
    /// s'annonce déjà ailleurs.
    private func finishRenewalBatch() {
        let kept = libraryStore.watchlistItems.filter { entry in
            guard let before = renewalBatch[entry.id], let after = entry.expiresAt else { return false }
            return after > before
        }.count
        renewalBatch = [:]
        if kept > 0 { renewedCount = kept }
    }

    // MARK: - Contenu

    /// Typée plutôt qu'un ternaire `nil`/méthode dans le `body`, que le
    /// solveur de types de Xcode ne résout pas toujours.
    private var rejectTonightAction: (() -> Void)? {
        guard model.tonightHasAlternative else { return nil }
        return { rejectTonight() }
    }

    private func rejectTonight() {
        Haptics.impact(.light)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            model.rejectTonight()
        }
    }

    private static let topID = "watchlist.top"

    private var content: some View {
        ScrollViewReader { proxy in
            list
                .onChange(of: model.listRequest) { _, _ in
                    proxy.scrollTo(Self.topID, anchor: .top)
                }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                // La recherche et la sélection portent sur la liste : ce qui la
                // précède leur laisse la place.
                if !model.isSearching, !model.isSelecting {
                    lead
                }

                Section {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if model.groups.isEmpty, model.tonight == nil {
                            LibraryNoMatch(isSearching: model.filters.isSearching) {
                                model.clearFilters()
                                model.stopSearching()
                            }
                        }
                        ForEach(model.groups) { group in
                            groupSection(group)
                        }
                        budgetFooter
                    }
                    .padding(.top, 6)
                    .padding(.bottom, model.isSelecting ? LibrarySelectionBar.clearance + 24 : 24)
                } header: {
                    LibraryToolbar(
                        model: model,
                        sheet: $sheet,
                        searchLabel: String(localized: "Chercher dans ta watchlist", bundle: .app),
                        isLoading: model.isEnriching,
                        onAdd: { showAdd = true }
                    )
                }
            }
            .id(Self.topID)
            .foldsTabBar()
            .wideColumn(Wide.page)
        }
        .scrollDismissesKeyboard(.immediately)
        // Ease-out : la liste répond à un appui sur une puce.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.budget)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.axis)
    }

    @ViewBuilder
    private var lead: some View {
        if let pick = model.tonight {
            TonightCardView(
                pick: pick,
                platformName: platformName(for: pick.item),
                budget: model.budget,
                onBudget: { showBudget = true },
                onOpen: { opened = pick.item.entry.mediaItem },
                onWatch: { watch(pick.item) { opened = $0 } },
                onReject: rejectTonightAction
            ) {
                actions(for: pick.item) { opened = $0 }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .transition(.opacity)
            .id(pick.item.id)
        }

        if showsRule {
            ruleNote
        }

        if libraryStore.preferredPlatformIDs.isEmpty {
            declarePlatformsBanner
        }

        if showsCopiedLink {
            copiedLinkBanner
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 10)
                .transition(.opacity.combined(with: .offset(y: -6)))
        }
    }

    private func openAddSource() {
        guard let source = addSource else { return }
        addSource = nil
        switch source {
        case .search: showSearch = true
        case .discover: selectedTab = 2
        case .tiktok: videoLink = VideoLinkRequest(pastedText: nil)
        }
    }

    /// Sans plateforme déclarée, « Disponible chez vous » ne peut rien vouloir
    /// dire : on le remplace par l'invitation à les déclarer, plutôt que
    /// d'afficher un groupe systématiquement vide.
    /// Une invitation n'est pas une carte : c'est une ligne, entre deux filets,
    /// précédée du point. Le même dispositif que la remarque de la fiche film.
    ///
    /// Elle ouvre le sélecteur, et non le profil. Elle y menait auparavant, ce
    /// qui obligeait à traverser le profil puis les réglages pour trouver la
    /// grille — trois écrans pour une invitation qui tient en un tap.
    /// `PlatformPickerSheet` est le sélecteur unique de l'application ;
    /// l'accueil l'ouvre déjà directement.
    private var declarePlatformsBanner: some View {
        Button {
            showPlatformSheet = true
        } label: {
            HStack(alignment: .top, spacing: 11) {
                PlanLight().padding(.top, 6)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Choisis tes plateformes", bundle: .app)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink)
                    Text("Pour savoir ce que tu peux regarder tout de suite.", bundle: .app)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { PlanEdge() }
            .overlay(alignment: .bottom) { PlanEdge() }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
    }

    // MARK: - Rangées

    private var posterWidth: CGFloat {
        isWide ? Wide.rail : isLargeType ? 148 : 104
    }

    private var gridColumns: [GridItem] {
        GridItem.posters(widthClass, count: isLargeType ? 2 : 3, alignment: .top)
    }

    private func groupSection(_ group: WatchlistGroup) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { openedGroup = group.id } label: {
                LibraryShelfHeader(
                    title: group.title,
                    count: group.items.count,
                    tint: group.kind == .leaving ? Ink.warn : Ink.ink,
                    opens: !model.isSelecting
                )
            }
            .buttonStyle(.plain)
            // Pendant une sélection, on reste sur la page où l'on coche.
            .allowsHitTesting(!model.isSelecting)
            .accessibilityHint(String(localized: "Tout voir", bundle: .app))

            LibraryShelf(isGrid: model.isGrid, columns: gridColumns, spacing: 10) {
                ForEach(group.items) { item in
                    tile(item, in: group, width: model.isGrid ? nil : posterWidth) { opened = $0 }
                }
            }
        }
    }

    private func tile(
        _ item: WatchlistItem, in group: WatchlistGroup, width: CGFloat?, open: @escaping (MediaItem) -> Void
    ) -> some View {
        let expiry = item.expiry(now: model.today)
        let preferred = preferredPlatform(for: item)
        return Button {
            if model.isSelecting {
                model.toggleSelection([item.id])
            } else {
                open(item.entry.mediaItem)
            }
        } label: {
            WatchlistTile(
                item: item,
                expiry: expiry,
                line: line(for: item, expiry: expiry, in: group.kind),
                platform: preferred ?? item.providerIDs.lazy.compactMap { catalog.platform(forProvider: $0) }.first,
                isLaunchable: preferred != nil || libraryStore.preferredPlatformIDs.isEmpty,
                width: width,
                isWriting: isWriting(item),
                isSelected: model.isSelecting ? model.selection.contains(item.id) : nil
            )
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .accessibilityAddTraits(model.isSelecting && model.selection.contains(item.id) ? .isSelected : [])
        .contextMenu { if !model.isSelecting { actions(for: item, open: open) } }
        .accessibilityActions { if !model.isSelecting { actions(for: item, open: open) } }
    }

    /// Une seule information sous le titre, la plus utile : le délai quand il
    /// presse, l'épisode d'une saison, puis d'où vient le film, puis sa durée.
    private func line(
        for item: WatchlistItem, expiry: WatchlistExpiry?, in kind: WatchlistGroup.Kind?
    ) -> String? {
        if let expiry, expiry.isSoon { return expiry.label }
        if let episode = episodeLine(for: item) { return episode }
        if kind == .recommended, let who = item.entry.recommendedByText { return who }
        if kind == .social, let source = item.entry.socialSourceText { return source }
        if let seen = rewatchLine(for: item) { return seen }
        return item.runtimeText ?? item.entry.releaseDate.map { String($0.prefix(4)) }
    }

    /// Un film déjà vu se reconnaît dans la liste : « Déjà vu 2 fois ».
    private func rewatchLine(for item: WatchlistItem) -> String? {
        guard item.entry.isRewatch else { return nil }
        let count = libraryStore.viewCount(of: item.entry.mediaItem)
        return count > 1
            ? String(localized: "Déjà vu \(count) fois", bundle: .app)
            : String(localized: "Déjà vu", bundle: .app)
    }

    /// « Épisode 5 sur 10 ». La saison, elle, est écrite sur l'affiche.
    private func episodeLine(for item: WatchlistItem) -> String? {
        guard item.entry.isSeason else { return nil }
        let episode = item.entry.episodeToPlay
        if item.isAwaitingEpisode {
            if let date = item.nextAirDate, let day = TVDate.shortDay(date) {
                return String(localized: "Épisode \(episode) le \(day)", bundle: .app)
            }
            return String(localized: "Épisode \(episode) à venir", bundle: .app)
        }
        if item.entry.nextEpisode != nil, let total = item.episodes {
            return String(localized: "Épisode \(episode) sur \(total)", bundle: .app)
        }
        return item.episodes.map { String(localized: "\($0) épisodes", bundle: .app) }
    }

    /// Les actions d'un titre : dans le menu de l'appui long, et dans le rotor
    /// de VoiceOver.
    @ViewBuilder
    private func actions(for item: WatchlistItem, open: @escaping (MediaItem) -> Void) -> some View {
        let isBusy = isWriting(item)
        // Personne n'a vu un épisode qui n'est pas sorti.
        if !item.isAwaitingEpisode {
            Button { watch(item, open: open) } label: {
                Label(String(localized: "Je le regarde", bundle: .app), systemImage: "play")
            }
            .disabled(isBusy)

            Button { markSeen(item) } label: {
                Label(seenLabel(for: item), systemImage: "checkmark")
            }
            .disabled(isBusy)
        }

        if let expiry = item.expiry(now: model.today), expiry.daysLeft < WatchlistExpiry.lifetimeDays {
            Button { libraryStore.renewWatchlistEntry(item.entry) } label: {
                Label(String(localized: "Garder 90 jours de plus", bundle: .app), systemImage: "clock")
            }
            .disabled(isBusy)
        }

        if !item.entry.isSeason {
            Button { composerItem = item.entry.mediaItem } label: {
                Label(String(localized: "Recommander", bundle: .app), systemImage: "paperplane")
            }
        }

        Button(role: .destructive) {
            if item.entry.isStartedSeason {
                leaving = item.entry
            } else {
                libraryStore.removeFromWatchlist(item.entry.mediaItem)
            }
        } label: {
            Label(String(localized: "Retirer de ma watchlist", bundle: .app), systemImage: "xmark")
        }
        .disabled(isBusy)
    }

    /// Le libellé dit toujours ce qui va être écrit : le dernier épisode range
    /// la saison en galerie, les autres font avancer d'un.
    private func seenLabel(for item: WatchlistItem) -> String {
        guard item.entry.isSeason else {
            return item.entry.isRewatch
                ? String(localized: "Revu", bundle: .app)
                : String(localized: "Vu", bundle: .app)
        }
        return item.isOnLastEpisode == false
            ? String(localized: "Épisode \(item.entry.episodeToPlay) vu", bundle: .app)
            : String(localized: "Saison vue", bundle: .app)
    }

    private func markSeen(_ item: WatchlistItem) {
        if item.isOnLastEpisode == false {
            libraryStore.setNextEpisode(item.entry, to: item.entry.episodeToPlay + 1)
        } else {
            libraryStore.addToGallery(item.entry.mediaItem)
        }
    }

    // MARK: - Sélection

    private var selectedItems: [WatchlistItem] {
        model.items.filter { model.selection.contains($0.id) && !isWriting($0) }
    }

    @ViewBuilder
    private var selectionBar: some View {
        if model.isSelecting {
            let selected = selectedItems
            LibrarySelectionBar(
                count: model.selection.count,
                isEverythingSelected: model.isEverythingSelected,
                actions: [
                    LibrarySelectionAction(
                        title: String(localized: "Vu", bundle: .app), icon: "checkmark",
                        isEnabled: selected.contains { !$0.isAwaitingEpisode },
                        run: { markSelectionSeen() }
                    ),
                    LibrarySelectionAction(
                        title: String(localized: "+ 90 jours", bundle: .app), icon: "clock",
                        isEnabled: selected.contains { $0.expiry(now: model.today) != nil },
                        run: { renewSelection() }
                    ),
                    LibrarySelectionAction(
                        title: String(localized: "Retirer", bundle: .app), icon: "xmark", isDestructive: true,
                        isEnabled: !selected.isEmpty,
                        run: { confirmsRemoval = true }
                    ),
                ],
                onEverything: { model.toggleEverything() },
                onDone: { model.stopSelecting() }
            )
        }
    }

    /// Une saison cochée est vue en entier : on a dit « vu » de la saison, pas
    /// de son prochain épisode. Celle qui attend un épisode reste.
    private func markSelectionSeen() {
        send(selectedItems.filter { !$0.isAwaitingEpisode }.map { .status(.seen, $0.entry.mediaItem) })
    }

    /// L'attente se lit sur chaque affiche. Ce qui n'est pas passé se recoche.
    private func send(_ writes: [LibraryWrite]) {
        model.stopSelecting()
        Task { refused = await libraryStore.write(writes) }
    }

    private func renewSelection() {
        let kept = selectedItems.filter { $0.expiry(now: model.today) != nil }
        if kept.count > 1 {
            renewalBatch = Dictionary(
                kept.compactMap { item in item.entry.expiresAt.map { (item.id, $0) } },
                uniquingKeysWith: { first, _ in first }
            )
        }
        send(kept.map { .renew($0.entry) })
    }

    private var removalQuestion: String {
        String(localized: "Retirer \(selectedItems.count) titres de ta watchlist ?", bundle: .app)
    }

    private func removeSelection() {
        // Un tri de plusieurs titres : on ne demande pas pour chaque série si
        // elle est arrêtée, donc aucune ne compte comme telle.
        send(selectedItems.map { .status(.none, $0.entry.mediaItem, [.keepsSeries]) })
    }

    private func isWriting(_ item: WatchlistItem) -> Bool {
        libraryStore.pendingNextEpisode(for: item.entry) != nil
            || libraryStore.pendingStatus(for: item.entry.mediaItem) != nil
            || libraryStore.isRenewing(item.entry)
    }

    @ViewBuilder
    private var budgetFooter: some View {
        if model.hiddenByBudget > 0 {
            Button {
                model.budget = .any
            } label: {
                Text(model.hiddenByBudget == 1
                     ? String(localized: "\(model.hiddenByBudget) film dépasse \(model.budget.label) · Tout voir", bundle: .app)
                     : String(localized: "\(model.hiddenByBudget) films dépassent \(model.budget.label) · Tout voir", bundle: .app))
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 22)
        }
    }

    // MARK: - Actions

    /// « Je le regarde » : une saison avance d'un épisode, ou part en galerie
    /// si c'était le dernier.
    ///
    /// Un film ouvre sa plateforme et reste dans la watchlist : on ne l'a pas
    /// encore vu. La question du lendemain le rangera, avec ce qu'on en a
    /// pensé. Sans notifications possibles (refusées dans iOS, ou « Après un
    /// film » coupé), personne ne poserait la question : le film part alors en
    /// galerie tout de suite, comme avant.
    private func watch(_ item: WatchlistItem, open: @escaping (MediaItem) -> Void) {
        Haptics.success()
        if item.entry.isSeason {
            // Sans nombre d'épisodes connu, on avance d'un épisode : un bouton
            // qui ne dit pas « saison vue » ne doit jamais fermer la saison.
            if item.isOnLastEpisode == true {
                libraryStore.addToGallery(item.entry.mediaItem)
            } else {
                libraryStore.setNextEpisode(item.entry, to: item.entry.episodeToPlay + 1)
            }
            return
        }
        Task {
            if await NotificationPermission.shared.filmStarted(item.entry.mediaItem) {
                // Aucune plateforme connue, ou aucune qu'on sache ouvrir : rien
                // ne se passait à l'écran. La fiche dit où le trouver.
                if !openPlatform(for: item) {
                    open(item.entry.mediaItem)
                }
            } else {
                libraryStore.addToGallery(item.entry.mediaItem)
            }
        }
    }

    /// L'app de la plateforme si elle est installée, sinon son site. Tes
    /// plateformes d'abord, comme sur la fiche et dans CinéMatch. Faux quand
    /// il n'y avait rien à ouvrir.
    @discardableResult
    private func openPlatform(for item: WatchlistItem) -> Bool {
        let preferred = Set(libraryStore.preferredPlatformIDs.compactMap(Int.init))
        let providers = item.providerIDs.filter { preferred.contains($0) }
            + item.providerIDs.filter { !preferred.contains($0) }
        for providerID in providers {
            for candidate in StreamingProviderLink.appURLs(forProviderID: providerID, title: item.entry.title)
            where UIApplication.shared.canOpenURL(candidate) {
                UIApplication.shared.open(candidate)
                return true
            }
        }
        guard let webURL = providers.lazy.compactMap(TMDBDetailWatchProviderItem.webURL(forProviderID:)).first
        else { return false }
        openURL(webURL)
        return true
    }

    private func preferredPlatform(for item: WatchlistItem) -> StreamingPlatform? {
        let preferred = Set(libraryStore.preferredPlatformIDs.compactMap(Int.init))
        guard let providerID = item.providerIDs.first(where: { preferred.contains($0) }) else {
            return nil
        }
        return catalog.platform(forProvider: providerID)
    }

    private func platformName(for item: WatchlistItem) -> String? {
        preferredPlatform(for: item)?.name
    }

    // MARK: - Vide

    private var emptyState: some View {
        PlanEmptyState(
            icon: .salle,
            title: String(localized: "Rien en attente", bundle: .app),
            message: String(localized: "Dans Découvrir, fais glisser un film vers le haut pour l'ajouter à ta watchlist.", bundle: .app),
            actionTitle: String(localized: "Trouver des films", bundle: .app),
            action: { selectedTab = 2 },
            secondaryTitle: String(localized: "Ajouter depuis TikTok", bundle: .app),
            secondaryAction: { videoLink = VideoLinkRequest(pastedText: nil) }
        )
    }

    // MARK: - Lien copié

    private var showsCopiedLink: Bool {
        guard let copiedLinkStamp else { return false }
        return copiedLinkStamp != handledLinkStamp
    }

    /// iOS dit si le presse-papiers porte un lien web sans en livrer le
    /// contenu : la question ne déclenche pas l'alerte « Coller depuis… ».
    /// On ne sait donc pas s'il vient de TikTok, d'où le texte prudent du
    /// bandeau.
    private func checkPasteboard() async {
        let board = UIPasteboard.general
        let stamp = board.changeCount
        guard board.hasStrings || board.hasURLs else {
            copiedLinkStamp = nil
            return
        }
        let patterns = try? await board.detectedPatterns(for: [\UIPasteboard.DetectedValues.probableWebURL])
        let hasLink = patterns?.contains(\UIPasteboard.DetectedValues.probableWebURL) == true
        withAnimation(Metrics.unfold) {
            copiedLinkStamp = hasLink ? stamp : nil
        }
    }

    private var copiedLinkBanner: some View {
        HStack(spacing: 12) {
            PlanLight()

            VStack(alignment: .leading, spacing: 2) {
                Text("Un lien est copié", bundle: .app)
                    .planFont(14)
                    .foregroundStyle(Ink.ink)
                Text("Si c'est une vidéo TikTok, on trouve le film.", bundle: .app)
                    .planFont(12)
                    .foregroundStyle(Ink.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            // Le bouton du système, qui colle sans l'alerte d'iOS. Il attend
            // du texte : TikTok copie son lien en texte.
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in
                    handledLinkStamp = copiedLinkStamp
                    videoLink = VideoLinkRequest(pastedText: text)
                }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.roundedRectangle(radius: Metrics.radius))
            .controlSize(.small)
            .tint(Ink.paper)
            .id(copiedLinkStamp)

            Button {
                withAnimation(Metrics.unfold) { handledLinkStamp = copiedLinkStamp }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.ink3)
                    .frame(width: 28, height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Ignorer", bundle: .app))
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(Ink.ground2, in: RoundedRectangle(cornerRadius: Metrics.radius))
    }

    /// Les affiches du mur de la feuille : celles de la bibliothèque, en
    /// petit. Mélangées à chaque ouverture, pour que le mur ne soit jamais
    /// deux fois le même.
    private var wallPosters: [URL] {
        let paths = libraryStore.galleryItems.compactMap(\.posterPath)
            + libraryStore.watchlistItems.compactMap(\.posterPath)
        return Array(Set(paths)).shuffled().prefix(36).compactMap {
            URL(string: "https://image.tmdb.org/t/p/w92\($0)")
        }
    }
}
