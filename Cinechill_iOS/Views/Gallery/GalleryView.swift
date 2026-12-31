//
//  GalleryView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La galerie : la collection en rangées d'affiches, à ranger par époque, par
/// genre, par réalisateur ou par saga, et à filtrer. Les sagas commencées se
/// proposent en haut.
///
/// Toutes les affiches ont la même taille. Elles ont longtemps grandi avec le
/// volume de leur rangée : la collection se lisait comme un graphique, mais les
/// petites rangées n'étaient plus lisibles. Le compte, à droite, le dit.
struct GalleryView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: GalleryViewModel
    @Binding var selectedTab: Int

    @EnvironmentObject private var authService: AuthService
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var profileStore: UserProfileStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(BadgesViewModel.self) private var badgesModel
    @Environment(MediaCatalog.self) private var catalog

    @State private var showProfile = false
    @State private var composerItem: MediaItem?
    /// Un film à cœur dont on a demandé le retrait : le cœur part avec lui,
    /// on le demande d'abord, comme la fiche.
    @State private var pendingRemoval: MediaItem?
    @State private var outcome: SuggestionOutcome?
    @State private var sheet: LibrarySheet?
    @State private var confirmsRemoval = false
    /// Les affiches par ligne quand les doigts se sont posés.
    @State private var pinchStart: Int?
    /// La rangée ouverte en grand, ou la saga ouverte depuis « Sagas à finir ».
    @State private var openedBand: GalleryBand?
    /// Ce qu'une sélection n'a pas pu enregistrer.
    @State private var refused: Set<String> = []
    /// Un film qui manque à une saga, dont on veut voir la fiche.
    @State private var openedMissing: MediaItem?

    var body: some View {
        NavigationStack {
            ZStack {
                PlanGround().ignoresSafeArea()

                // Avant le premier instantané, une liste vide n'est pas un
                // état vide : il clignotait au lancement d'un compte neuf.
                if libraryStore.galleryItems.isEmpty && !libraryStore.hasLoadedGalleryOnce {
                    CinechillSpinner(size: 26)
                } else if libraryStore.galleryItems.isEmpty {
                    emptyState.padding(.horizontal, 34)
                } else {
                    content
                }
            }
            .safeAreaInset(edge: .top) {
                AppHeaderView(title: String(localized: "Galerie", bundle: .app), onProfileTap: { showProfile = true })
            }
            .navigationBarHidden(true)
            .tabRoot()
            // Des liens par valeur, et non par destination : retirer un film de
            // la frise depuis sa fiche retirait le lien qui l'avait poussée, et
            // la fiche pouvait se refermer seule.
            .navigationDestination(for: MediaItem.self) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(item: $openedBand) { band in
                bandGrid(band)
            }
            .navigationDestination(item: $openedMissing) { item in
                ItemDetailView(item: item)
            }
            .fullScreenCover(isPresented: $showProfile) {
                ProfileView(badgesModel: badgesModel)
                    .environmentObject(profileStore)
                    .environmentObject(libraryStore)
                    .environmentObject(authService)
                    .environmentObject(socialStore)
            }
            .librarySheets(model, sheet: $sheet)
            .overlay(alignment: .bottom) { if openedBand == nil { outcomeBanner } }
            .overlay(alignment: .bottom) { selectionBar }
        }
        .sheet(item: $composerItem) { item in
            SuggestionComposerSheet(item: item) { result in
                guard !result.isSilent else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                    outcome = result
                }
            }
            .environmentObject(socialStore)
        }
        .task {
            // Les bandes se rangent sans attendre le répertoire des genres :
            // sur un réseau lent, la galerie restait sans bandes jusqu'à sa
            // réponse. Les noms de genres les rejoignent à son arrivée.
            syncModel()
            await catalog.loadIfNeeded()
            syncModel()
        }
        // Un onglet caché ne demande rien : les sagas se chargent quand on
        // regarde sa galerie.
        .task(id: isSelectedTab ? model.sagaRequest : nil) {
            if isSelectedTab { await model.loadSagas() }
        }
        .task(id: outcome) {
            guard outcome != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeOut(duration: 0.25)) { outcome = nil }
        }
        .asksBeforeLeavingGallery($pendingRemoval)
        .alert(removalQuestion, isPresented: $confirmsRemoval) {
            Button(String(localized: "Retirer", bundle: .app), role: .destructive) { removeSelection() }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        } message: {
            let loved = model.selectedEntries.filter(\.isLoved).count
            if loved == 1 {
                Text("Ton coup de cœur part aussi.", bundle: .app)
            } else if loved > 1 {
                Text("Tes coups de cœur partent aussi.", bundle: .app)
            }
        }
        .onChange(of: libraryStore.galleryItems) { _, items in
            // Plus rien à cocher : la barre d'onglets revient.
            if items.isEmpty { model.stopSelecting() }
            syncModel()
        }
        .onChange(of: isSelectedTab) { _, isSelected in
            if !isSelected { model.stopSelecting() }
        }
        .onChange(of: refused) { _, ids in
            if isSelectedTab { model.reselect(ids) }
            refused = []
        }
        .onChange(of: catalog.genreNames) { _, _ in syncModel() }
    }

    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isSelectedTab) private var isSelectedTab

    private func syncModel() {
        model.update(entries: libraryStore.galleryItems, genreNames: catalog.genreNames)
    }

    private func bandGrid(_ band: GalleryBand) -> some View {
        GalleryBandGridView(opened: band, model: model) { tileView($0, isFullPage: true) }
            .overlay(alignment: .bottom) { outcomeBanner }
    }

    @ViewBuilder
    private var outcomeBanner: some View {
        if let outcome {
            SuggestionOutcomeBanner(outcome: outcome)
        }
    }

    // MARK: - Contenu

    private static let listID = "gallery.list"

    private var content: some View {
        ScrollViewReader { proxy in
            list {
                model.axis = .saga
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                    proxy.scrollTo(Self.listID, anchor: .top)
                }
            }
        }
    }

    private func list(onAllSagas: @escaping () -> Void) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                // La recherche et la sélection portent sur la liste : ce qui la
                // précède leur laisse la place.
                if !model.isSearching, !model.isSelecting {
                    GallerySignatureView(
                        signature: model.signature,
                        watchMinutes: libraryStore.watchTime.totalMinutes,
                        selectedGenres: model.filters.genres(),
                        onGenre: { model.filters.toggleOnly(genre: $0) },
                        onOthers: { sheet = .filters }
                    )
                    // Parmi quelques titres filtrés, une saga à finir serait
                    // une réponse à une autre question.
                    if !model.isFiltered, !model.sagasToFinish.isEmpty {
                        SagasToFinishRow(sagas: model.sagasToFinish, onAll: onAllSagas) { openedBand = $0.band }
                    }
                }

                Color.clear.frame(height: 0).id(Self.listID)

                Section {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if model.bands.isEmpty, model.axis == .saga, model.filters.isEmpty {
                            GallerySagaStatus(isLoading: model.isLoadingSagas, failed: model.sagasFailed) {
                                Task { await model.loadSagas() }
                            }
                        } else if model.bands.isEmpty {
                            LibraryNoMatch(isSearching: model.filters.isSearching) {
                                model.clearFilters()
                                model.stopSearching()
                            }
                        }
                        ForEach(model.bands) { band in
                            bandView(band)
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, model.isSelecting ? LibrarySelectionBar.clearance + 26 : 26)
                } header: {
                    LibraryToolbar(
                        model: model,
                        sheet: $sheet,
                        searchLabel: String(localized: "Chercher dans ta galerie", bundle: .app),
                        searchPrompt: String(localized: "Un titre, un réalisateur", bundle: .app)
                    )
                }
            }
            .foldsTabBar()
        }
        .scrollDismissesKeyboard(.immediately)
        .simultaneousGesture(pinch, including: model.isGrid ? .all : .subviews)
        .accessibilityActions {
            if model.isGrid {
                if model.columns < GalleryViewModel.gridColumns.upperBound {
                    Button(String(localized: "Affiches plus petites", bundle: .app)) { setColumns(model.columns + 1) }
                }
                if model.columns > GalleryViewModel.gridColumns.lowerBound {
                    Button(String(localized: "Affiches plus grandes", bundle: .app)) { setColumns(model.columns - 1) }
                }
            }
        }
        // Ease-out : le changement d'axe répond à un appui, la réponse doit
        // partir vite et se poser doucement.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: model.axis)
    }

    // MARK: - Grille

    /// Écarter les doigts agrandit les affiches, les rapprocher en montre plus.
    /// Un cran de plus à chaque quart de taille, dans les deux sens.
    private var pinch: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.05)
            .onChanged { value in
                let start = pinchStart ?? model.columns
                if pinchStart == nil { pinchStart = start }
                let steps = Int((log(value.magnification) / log(1.3)).rounded())
                setColumns(start - steps)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func setColumns(_ count: Int) {
        let before = model.columns
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { model.setColumns(count) }
        // Un cran se sent : les doigts cachent ce qu'ils changent.
        if model.columns != before { Haptics.selection() }
    }

    private var gridColumns: [GridItem] {
        // Le texte agrandi garde des affiches où la plaque se lit.
        let count = typeSize.isAccessibilitySize ? model.columns - 1 : model.columns
        let minimum = Wide.gridPoster * 3 / CGFloat(model.columns)
        return GridItem.posters(widthClass, count: count, minimum: minimum, alignment: .top)
    }

    private var posterWidth: CGFloat? {
        if model.isGrid { return nil }
        return widthClass.isWide ? GalleryViewModel.posterWidth * 1.45 : GalleryViewModel.posterWidth
    }

    private func bandView(_ band: GalleryBand) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { openedBand = band } label: {
                LibraryShelfHeader(
                    title: band.title,
                    subtitle: band.subtitle,
                    count: band.count,
                    countText: model.isSelecting ? nil : band.countText,
                    opens: !model.isSelecting
                )
            }
            .buttonStyle(.plain)
            // Pendant une sélection, on reste sur la page où l'on coche.
            .allowsHitTesting(!model.isSelecting)
            .accessibilityHint(String(localized: "Tout voir", bundle: .app))

            LibraryShelf(isGrid: model.isGrid, columns: gridColumns) {
                ForEach(band.tiles) { tile in
                    tileView(tile)
                }
                // On ne coche que ce qu'on a.
                if !model.isSelecting {
                    ForEach(band.missing) { part in
                        MissingFilmTile(part: part, width: posterWidth) { openedMissing = $0 }
                    }
                }
            }
        }
    }

    /// Une tuile. Un film garde son menu ; une série, qui peut réunir plusieurs
    /// saisons, ouvre son dossier et n'en a pas : une action de masse sur trois
    /// saisons d'un appui long serait un piège. La sélection, elle, les compte
    /// une par une.
    @ViewBuilder
    private func tileView(_ tile: GalleryTile, isFullPage: Bool = false) -> some View {
        if model.isSelecting {
            let ids = tile.entries.map(\.id)
            let isOn = model.selection.isSuperset(of: ids)
            Button { model.toggleSelection(ids) } label: {
                poster(tile, isFullPage: isFullPage)
                    .overlay {
                        LibrarySelectionMark(isOn: isOn)
                            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                    }
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        } else {
            switch tile {
            case .series:
                if let destination = tile.destination {
                    NavigationLink(value: destination) { poster(tile, isFullPage: isFullPage) }
                        .buttonStyle(PressableScaleStyle(scale: 0.96))
                        .accessibilityValue(state(of: tile))
                }
            case .film(let entry):
                filmTile(entry, tile, isFullPage: isFullPage)
            }
        }
    }

    /// À cinq par ligne sur un téléphone, « 3 saisons » ne tient plus : on
    /// montre l'affiche entière plutôt qu'une étiquette coupée.
    private var showsPlate: Bool {
        !model.isGrid || widthClass.isWide || typeSize.isAccessibilitySize || model.columns < 5
    }

    private func isMoving(_ tile: GalleryTile) -> Bool {
        tile.entries.contains {
            libraryStore.isViewCountPending(id: $0.id) || libraryStore.pendingStatus(for: $0.mediaItem) != nil
        }
    }

    private func isLovePending(_ tile: GalleryTile) -> Bool {
        tile.entries.contains { libraryStore.isLovePending(id: $0.id) }
    }

    /// - Parameter isFullPage: sur la page d'une rangée, trois par ligne quelle
    ///   que soit la grille : la plaque y tient toujours.
    private func poster(_ tile: GalleryTile, isFullPage: Bool) -> some View {
        // Le cœur confirmé seulement : pendant l'écriture, le faisceau prend
        // sa place, et le cœur ne bouge qu'une fois Firestore revenu.
        let isPending = isLovePending(tile)
        let isMoving = isMoving(tile)
        return LibraryPoster(posterPath: tile.posterPath, title: tile.title, width: isFullPage ? nil : posterWidth)
            // En haut à gauche : la plaque et le cœur ne se touchent jamais.
            .overlay(alignment: .topLeading) {
                if showsPlate || isFullPage, let plate = tile.plate { PosterPlate(text: plate) }
            }
            // Sans ce signe, « Coup de cœur » dans le menu ne changeait rien à
            // l'écran.
            .overlay(alignment: .bottomTrailing) {
                if isPending {
                    CinechillSpinner(size: 14)
                        .padding(3)
                        .transition(.opacity)
                } else if tile.isLoved {
                    Image(decorative: "ArtefactCoeur")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .shadow(color: Ink.ground.opacity(0.8), radius: 2)
                        .padding(4)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isMoving {
                    CinechillSpinner(size: 14)
                        .padding(3)
                        .transition(.opacity)
                } else if tile.viewCount > 1 {
                    RewatchBadge(count: tile.viewCount)
                        .transition(.opacity)
                }
            }
            .animation(Metrics.shift, value: tile.isLoved)
            .animation(Metrics.shift, value: isPending)
            .animation(Metrics.shift, value: tile.viewCount)
            .animation(Metrics.shift, value: isMoving)
    }

    /// Ce que l'affiche montre, pour VoiceOver.
    private func state(of tile: GalleryTile) -> String {
        if isLovePending(tile) || isMoving(tile) { return String(localized: "Enregistrement…", bundle: .app) }
        let isQueued = tile.entries.count == 1 && libraryStore.isInWatchlist(tile.entries[0].mediaItem)
        return [
            tile.plate,
            tile.viewCount > 1 ? String(localized: "vu \(tile.viewCount) fois", bundle: .app) : nil,
            tile.isLoved ? String(localized: "coup de cœur", bundle: .app) : nil,
            tile.entries.count == 1 && tile.entries[0].isDisliked ? String(localized: "pas aimé", bundle: .app) : nil,
            isQueued ? String(localized: "à revoir", bundle: .app) : nil,
        ].compactMap(\.self).joined(separator: ", ")
    }

    private func filmTile(_ entry: GalleryEntry, _ tile: GalleryTile, isFullPage: Bool) -> some View {
        NavigationLink(value: entry.mediaItem) { poster(tile, isFullPage: isFullPage) }
            .accessibilityValue(state(of: tile))
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            // Les mêmes actions à l'appui long et dans le rotor de VoiceOver.
            // Coût visuel au repos : zéro.
            .contextMenu { actions(for: entry) }
            .accessibilityActions { actions(for: entry) }
    }

    @ViewBuilder
    private func actions(for entry: GalleryEntry) -> some View {
        let isPending = libraryStore.isLovePending(id: entry.id)
        let isCounting = libraryStore.isViewCountPending(id: entry.id)
        let isMoving = libraryStore.pendingStatus(for: entry.mediaItem) != nil
        let isQueued = libraryStore.isInWatchlist(entry.mediaItem)

        // Le coup de cœur, même logique que le raccourci de
        // recommandation : coût visuel au repos, zéro.
        Button {
            Haptics.impact(.light, intensity: 0.8)
            libraryStore.setLove(
                entry.mediaItem,
                loved: !libraryStore.isLoved(entry.mediaItem)
            )
        } label: {
            if libraryStore.isLoved(entry.mediaItem) {
                Label(String(localized: "Retirer le coup de cœur", bundle: .app), systemImage: "heart.slash")
            } else {
                Label(String(localized: "Coup de cœur", bundle: .app), systemImage: "heart")
            }
        }
        // Pas de second ordre tant que le premier n'est pas revenu.
        .disabled(isPending)

        Button {
            Haptics.impact(.light, intensity: 0.8)
            libraryStore.setOpinion(entry.mediaItem, entry.isDisliked ? .none : .disliked)
        } label: {
            if entry.isDisliked {
                Label(String(localized: "Retirer « Pas aimé »", bundle: .app), systemImage: "hand.thumbsdown.slash")
            } else {
                Label(String(localized: "Pas aimé", bundle: .app), systemImage: "hand.thumbsdown")
            }
        }
        .disabled(isPending)

        Button {
            Haptics.impact(.light)
            if isQueued {
                libraryStore.removeFromWatchlist(entry.mediaItem)
            } else {
                libraryStore.rewatch(entry.mediaItem)
            }
        } label: {
            if isQueued {
                Label(String(localized: "Retirer de ma watchlist", bundle: .app), systemImage: "bookmark.slash")
            } else {
                Label(String(localized: "Revoir", bundle: .app), systemImage: "arrow.counterclockwise")
            }
        }
        .disabled(isMoving)

        Button {
            Haptics.impact(.light)
            libraryStore.setViewCount(entry.mediaItem, to: entry.viewCount + 1)
        } label: {
            Label(String(localized: "Vu une fois de plus", bundle: .app), systemImage: "plus")
        }
        .disabled(isCounting || entry.viewCount >= GalleryEntry.viewCounts.upperBound)

        Button {
            composerItem = entry.mediaItem
        } label: {
            Label(String(localized: "Recommander", bundle: .app), systemImage: "paperplane")
        }

        Button(role: .destructive) {
            Haptics.impact(.light)
            pendingRemoval = entry.mediaItem
        } label: {
            Label(String(localized: "Retirer de ma galerie", bundle: .app), systemImage: "xmark")
        }
        .disabled(isMoving)
    }

    // MARK: - Sélection

    @ViewBuilder
    private var selectionBar: some View {
        if model.isSelecting {
            let entries = model.selectedEntries
            // Tous déjà à cœur : l'action les retire.
            let unloves = !entries.isEmpty && entries.allSatisfy(\.isLoved)
            LibrarySelectionBar(
                count: entries.count,
                isEverythingSelected: model.isEverythingSelected,
                actions: [
                    LibrarySelectionAction(
                        title: unloves
                            ? String(localized: "Retirer le cœur", bundle: .app)
                            : String(localized: "Coup de cœur", bundle: .app),
                        icon: unloves ? "heart.slash" : "heart",
                        run: { loveSelection(!unloves) }
                    ),
                    LibrarySelectionAction(
                        title: String(localized: "Revoir", bundle: .app), icon: "arrow.counterclockwise",
                        isEnabled: entries.contains { !libraryStore.isInWatchlist($0.mediaItem) },
                        run: { rewatchSelection() }
                    ),
                    LibrarySelectionAction(
                        title: String(localized: "Retirer", bundle: .app), icon: "xmark", isDestructive: true,
                        run: { confirmsRemoval = true }
                    ),
                ],
                onEverything: { model.toggleEverything() },
                onDone: { model.stopSelecting() }
            )
        }
    }

    private func loveSelection(_ loved: Bool) {
        send(model.selectedEntries.filter { $0.isLoved != loved }.map {
            .opinion($0.mediaItem, loved ? .loved : .none)
        })
    }

    private func rewatchSelection() {
        send(model.selectedEntries.filter { !libraryStore.isInWatchlist($0.mediaItem) }.map {
            .status(.toWatch, $0.mediaItem, [.rewatch])
        })
    }

    /// L'attente se lit sur chaque affiche. Ce qui n'est pas passé se recoche.
    private func send(_ writes: [LibraryWrite]) {
        model.stopSelecting()
        Task { refused = await libraryStore.write(writes) }
    }

    private var removalQuestion: String {
        String(localized: "Retirer \(model.selectedEntries.count) titres de ta galerie ?", bundle: .app)
    }

    private func removeSelection() {
        send(model.selectedEntries.map { .status(.none, $0.mediaItem, [.everywhere]) })
    }

    // MARK: - Vide

    private var emptyState: some View {
        PlanEmptyState(
            icon: .hall,
            title: String(localized: "Ta galerie est vide", bundle: .app),
            message: String(localized: "Les films que tu as vus s'affichent ici. Plus il y en a, mieux on connaît tes goûts.", bundle: .app),
            actionTitle: String(localized: "Commencer à swiper", bundle: .app),
            action: { selectedTab = 2 }
        )
    }
}
