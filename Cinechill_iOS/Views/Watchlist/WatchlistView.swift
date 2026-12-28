//
//  WatchlistView.swift
//  Cinechill_iOS
//

import Combine
import SwiftUI
import UIKit

/// La watchlist — « La Séance ».
///
/// Rien n'est trié par date d'ajout, parce que ce n'est pas la question qu'on
/// se pose devant sa watchlist. Tout converge vers un seul choix : le temps
/// qu'on a, ce qu'on peut lancer maintenant, et une proposition à trancher.
struct WatchlistView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Les tailles d'accessibilité réorganisent les lignes plutôt que de les tronquer.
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
    /// Le film dont on veut voir la fiche, posé par un tap sur sa ligne.
    @State private var opened: MediaItem?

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
            .overlay(alignment: .top) { renewalToast }
            .safeAreaInset(edge: .top) {
                AppHeaderView(title: String(localized: "Watchlist", bundle: .app), onProfileTap: { showProfile = true })
            }
            .navigationBarHidden(true)
            .tabRoot()
            .navigationDestination(item: $opened) { item in
                ItemDetailView(item: item)
            }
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
        .onAppear {
            model.prepare(
                entries: libraryStore.watchlistItems,
                preferredPlatformIDs: libraryStore.preferredPlatformIDs,
                platforms: catalog.platforms
            )
        }
        .task {
            await catalog.loadIfNeeded()
            await syncModel()
        }
        .onChange(of: libraryStore.watchlistItems) { _, _ in
            updateRule()
            Task { await syncModel() }
        }
        .onChange(of: isSelectedTab, initial: true) { _, isSelected in
            updateRule()
            if isSelected { Task { await syncModel() } }
        }
        .onChange(of: model.listRequest) { _, _ in opened = nil }
        // Gardé depuis la fiche : elle le montre elle-même, et le mot passerait
        // derrière elle.
        .onChange(of: libraryStore.lastRenewal) { _, renewal in
            if let renewal, opened != nil || !isSelectedTab {
                libraryStore.acknowledgeRenewal(renewal.id)
            }
        }
        .onChange(of: libraryStore.preferredPlatformIDs) { _, _ in Task { await syncModel() } }
        .onChange(of: catalog.platforms) { _, _ in Task { await syncModel() } }
        .task { await checkPasteboard() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.refreshDay()
            Task { await checkPasteboard() }
        }
        // Minuit, l'app restée ouverte. iOS prévient depuis le fil qu'il veut.
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in
            model.refreshDay()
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
            model.prepare(
                entries: libraryStore.watchlistItems,
                preferredPlatformIDs: libraryStore.preferredPlatformIDs,
                platforms: catalog.platforms
            )
            return
        }
        await model.update(
            entries: libraryStore.watchlistItems,
            preferredPlatformIDs: libraryStore.preferredPlatformIDs,
            platforms: catalog.platforms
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

    /// Le film gardé quitte « Ils partent bientôt » : le mot dit qu'il est
    /// toujours là, et pour combien de temps.
    @ViewBuilder
    private var renewalToast: some View {
        if let renewal = libraryStore.lastRenewal {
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

    /// Garder n'est proposé qu'à un film qui part bientôt : à quatre-vingts
    /// jours de la fin, l'action ne changerait rien.
    private func rotorAction(for item: WatchlistItem) -> PlanRowAction? {
        guard item.expiry(now: model.today)?.isSoon == true else { return nil }
        return PlanRowAction(label: String(localized: "Garder 90 jours de plus", bundle: .app), tint: Ink.ink) {
            libraryStore.renewWatchlistEntry(item.entry)
        }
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
            LazyVStack(alignment: .leading, spacing: 0) {
                budgetPicker
                    .id(Self.topID)

                if let pick = model.tonight {
                    TonightCardView(
                        pick: pick,
                        platformName: platformName(for: pick.item),
                        onWatch: { watch(pick.item) },
                        onReject: rejectTonightAction
                    )
                    .padding(.horizontal, Metrics.margin)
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
                        .padding(.bottom, 10)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }

                videoLinkRow

                ForEach(model.groups) { group in
                    groupSection(group)
                }

                budgetFooter
            }
            .padding(.bottom, 24)
            .foldsTabBar()
            .wideColumn(Wide.page)
        }
        // Ease-out : la liste répond à un appui sur une puce.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.budget)
    }

    private var budgetPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Text("Combien de temps ce soir ?", bundle: .app)
                    .planLabel()
                    .foregroundStyle(Ink.ink2)

                if model.isEnriching {
                    CinechillSpinner(size: 14)
                }
            }

            HStack(spacing: 7) {
                ForEach(TimeBudget.allCases) { budget in
                    PlanChip(title: budget.label, isOn: model.budget == budget) {
                        model.budget = budget
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 18)
        .padding(.bottom, 16)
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

    private func groupSection(_ group: WatchlistGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            groupHeader(group)

            // Une ligne garde la largeur où elle se lit d'un coup d'œil : sur
            // iPad, elles se rangent sur deux colonnes.
            if isWide {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 0, alignment: .top)], spacing: 6) {
                    rows(of: group)
                }
            } else {
                rows(of: group)
            }
        }
    }

    private func rows(of group: WatchlistGroup) -> some View {
        ForEach(group.items) { item in
            // Vers la gauche on l'a vu, vers la droite on n'en veut plus.
            let isEditing = (group.kind == .dormant && model.isTriaging)
                || (group.kind == .leaving && model.isKeeping)

            PlanSwipeRow(
                trailing: trailingAction(for: item),
                leading: PlanRowAction(
                    label: String(localized: "Retirer", bundle: .app),
                    tint: Ink.warn,
                    isFilled: false
                ) {
                    libraryStore.removeFromWatchlist(item.entry.mediaItem)
                },
                // La fiche s'ouvre au tap seul. Un `NavigationLink` est un
                // bouton : il s'armait au contact et partait même quand le
                // doigt avait amorcé un glissement, si bien qu'un film
                // qu'on hésitait à trier ouvrait sa fiche.
                onTap: { opened = item.entry.mediaItem },
                // Pendant le tri, la croix de retrait ou « + 90 jours »
                // prend la main : la surcouche du glissement les
                // recouvrirait.
                isEnabled: !isEditing,
                rotorAction: rotorAction(for: item)
            ) {
                row(item, in: group.kind)
            }
        }
    }

    /// « ILS PARTENT BIENTÔT », et à droite un compte, ou le lien qui ouvre les
    /// boutons du groupe. Les boutons n'apparaissent qu'à la demande : la ligne
    /// reste une ligne tant qu'on ne trie pas.
    private func groupHeader(_ group: WatchlistGroup) -> some View {
        // Le texte agrandi ne laisse pas la place d'un lien à côté du titre ;
        // celle d'un chiffre, si.
        let stacks = isLargeType && (group.kind == .leaving || group.kind == .dormant)
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(group.title)
                .planLabel()
                .foregroundStyle(headerTint(for: group.kind))
                .accessibilityAddTraits(.isHeader)

            if !stacks { Spacer(minLength: 0) }

            switch group.kind {
            case .leaving:
                headerLink(model.isKeeping
                           ? String(localized: "Terminé", bundle: .app)
                           : String(localized: "Garder plus longtemps", bundle: .app)) {
                    model.isKeeping.toggle()
                }
            case .dormant:
                headerLink(model.isTriaging
                           ? String(localized: "Terminé", bundle: .app)
                           : String(localized: "Faire le tri", bundle: .app)) {
                    model.isTriaging.toggle()
                }
            default:
                Text(verbatim: "\(group.items.count)")
                    .planLabel()
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private func headerLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(Metrics.unfold) { action() }
        } label: {
            Text(title)
                .planFont(12)
                .foregroundStyle(Ink.ink2)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                }
                // 44 pt de cible : le lien ne mesure que 15 pt de haut.
                .contentShape(Rectangle().inset(by: -15))
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
    }

    /// La lumière signale ce qui vient d'un ami, l'écart ce qui part bientôt ou
    /// dort depuis trop longtemps. Ce sont les deux seules teintes du système :
    /// l'orange d'iOS a laissé la place.
    private func headerTint(for kind: WatchlistGroup.Kind) -> Color {
        switch kind {
        case .recommended: Ink.light
        case .leaving, .dormant: Ink.warn
        default: Ink.ink3
        }
    }

    /// Deux lignes de texte et un filet : le titre et sa durée, puis le temps
    /// qu'il reste suivi de ce qu'on sait du film. Le délai vient en premier,
    /// toujours à la même place, et garde ses mots ; c'est la suite qui se
    /// coupe quand la place manque.
    private func row(_ item: WatchlistItem, in kind: WatchlistGroup.Kind) -> some View {
        let expiry = item.expiry(now: model.today)
        let showsKeep = kind == .leaving && model.isKeeping

        return HStack(spacing: 11) {
            // Sur une ligne de 30 pt, un visage se lit plus vite qu'une
            // vignette d'affiche : l'avatar prend sa place quand le film vient
            // de quelqu'un.
            if item.entry.isRecommended {
                HallAvatarStack(recommenders: item.entry.recommendedBy, size: isWide ? 44 : 30)
            } else {
                PosterTile(
                    posterPath: item.entry.posterPath,
                    title: item.entry.title,
                    width: isWide ? 44 : 30
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    // Aux tailles d'accessibilité, le titre prend la place
                    // qu'il lui faut : sur une ligne, il ne restait que
                    // quelques lettres.
                    Text(item.entry.title)
                        .planFont(13.5)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(isLargeType ? 3 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // La durée passe sous le titre quand le texte est très
                    // grand : à droite, elle lui volait la moitié de la ligne.
                    // Elle s'efface aussi devant « + 90 jours ».
                    if !isLargeType, !showsKeep, !isWriting(item), let runtime = item.runtimeText {
                        runtimeLabel(runtime)
                    }
                }

                detailLine(for: item, expiry: expiry)

                if isLargeType, !isWriting(item), let runtime = item.runtimeText {
                    runtimeLabel(runtime)
                }

                if let expiry {
                    PlanProgressRule(
                        fraction: expiry.fraction,
                        showsMarker: false,
                        tint: expiry.isSoon ? Ink.warn : Ink.ink2
                    )
                    .padding(.top, 1)
                }

                if isLargeType, showsKeep {
                    keepChip(for: item)
                }
            }

            // Ce qu'on vient d'écrire n'est montré qu'une fois confirmé : d'ici
            // là, l'attente se lit au bout de la ligne.
            if isWriting(item) {
                CinechillSpinner(size: 12)
            }

            if showsKeep, !isLargeType {
                keepChip(for: item)
            } else {
                platformBadge(for: item)
            }

            if kind == .dormant, model.isTriaging {
                Button {
                    Haptics.impact(.light)
                    libraryStore.removeFromWatchlist(item.entry.mediaItem)
                } label: {
                    WatchlistRemoveGlyph()
                        .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .foregroundStyle(Ink.warn)
                        .frame(width: 12, height: 12)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .transition(.opacity)
                .accessibilityLabel(String(localized: "Retirer \(item.entry.title) de la watchlist", bundle: .app))
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func runtimeLabel(_ runtime: String) -> some View {
        Text(runtime)
            .planFont(10.5)
            .monospacedDigit()
            .foregroundStyle(Ink.ink2)
            .fixedSize()
    }

    /// « Plus que 9 jours · Par Léa ». Pour une saison, la suite dit quoi
    /// lancer : c'est plus utile que la provenance, que l'avatar porte déjà.
    @ViewBuilder
    private func detailLine(for item: WatchlistItem, expiry: WatchlistExpiry?) -> some View {
        let line = seasonLine(for: item) ?? rewatchLine(for: item) ?? item.entry.recommendedByText ?? item.entry.socialSourceText
        let layout = isLargeType
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 0))

        if expiry != nil || line != nil {
            layout {
                if let expiry {
                    Text(expiry.label)
                        .foregroundStyle(expiry.isSoon ? Ink.warn : Ink.ink2)
                        .lineLimit(isLargeType ? 2 : 1)
                        .layoutPriority(1)
                }
                if let line {
                    Text(verbatim: expiry != nil && !isLargeType ? " · \(line)" : line)
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(isLargeType ? 2 : 1)
                        // Coupé au milieu : un nom long mangeait « et 1 autre ».
                        .truncationMode(.middle)
                }
            }
            .planFont(10.5)
            .monospacedDigit()
        }
    }

    /// Un film déjà vu se reconnaît dans la liste : « Déjà vu 2 fois ».
    private func rewatchLine(for item: WatchlistItem) -> String? {
        guard item.entry.isRewatch else { return nil }
        let count = libraryStore.viewCount(of: item.entry.mediaItem)
        return count > 1
            ? String(localized: "Déjà vu \(count) fois", bundle: .app)
            : String(localized: "Déjà vu", bundle: .app)
    }

    private func keepChip(for item: WatchlistItem) -> some View {
        PlanChip(title: String(localized: "+ 90 jours", bundle: .app), isOn: false) {
            libraryStore.renewWatchlistEntry(item.entry)
        }
        .fixedSize()
        .disabled(isWriting(item))
        .opacity(isWriting(item) ? 0.5 : 1)
        .transition(.opacity)
        .accessibilityLabel(String(localized: "Garder \(item.entry.title) 90 jours de plus", bundle: .app))
    }

    // MARK: - Les saisons

    /// « Saison 2 · épisode 5 sur 10 ». Écrit, jamais mesuré : une jauge se
    /// lirait comme un état, et la saison n'en a qu'un — à voir.
    private func seasonLine(for item: WatchlistItem) -> String? {
        guard let facts = item.entry.seasonFacts else { return nil }
        let season = facts.season
        let episode = item.entry.episodeToPlay
        if item.isAwaitingEpisode {
            if let date = item.nextAirDate, let day = TVDate.shortDay(date) {
                return String(localized: "Saison \(season) · épisode \(episode) le \(day)", bundle: .app)
            }
            return String(localized: "Saison \(season) · épisode \(episode) à venir", bundle: .app)
        }
        if item.entry.nextEpisode != nil, let total = facts.episodes, total > 0 {
            return String(localized: "Saison \(season) · épisode \(episode) sur \(total)", bundle: .app)
        }
        if let total = facts.episodes, total > 0 {
            return String(localized: "Saison \(season) · \(total) épisodes", bundle: .app)
        }
        return String(localized: "Saison \(season)", bundle: .app)
    }

    private func isWriting(_ item: WatchlistItem) -> Bool {
        libraryStore.pendingNextEpisode(for: item.entry) != nil
            || libraryStore.pendingStatus(for: item.entry.mediaItem) != nil
            || libraryStore.isRenewing(item.entry)
    }

    /// Vers la droite : « vu » pour un film, un épisode de plus pour une
    /// saison — et « saison vue » sur le dernier, parce que le même geste la
    /// range alors en galerie. Le libellé dit toujours ce qui va être écrit.
    private func trailingAction(for item: WatchlistItem) -> PlanRowAction? {
        // Personne n'a vu un épisode qui n'est pas sorti : la ligne ne glisse
        // que vers la gauche, pour la retirer.
        guard !item.isAwaitingEpisode else { return nil }
        guard item.entry.isSeason else {
            return PlanRowAction(label: item.entry.isRewatch
                ? String(localized: "Revu", bundle: .app)
                : String(localized: "Vu", bundle: .app), tint: Ink.ink) {
                libraryStore.addToGallery(item.entry.mediaItem)
            }
        }
        // Nombre d'épisodes inconnu : le glissement range la saison et le dit.
        if item.isOnLastEpisode != false {
            return PlanRowAction(label: String(localized: "Saison vue", bundle: .app), tint: Ink.paper) {
                libraryStore.addToGallery(item.entry.mediaItem)
            }
        }
        return PlanRowAction(label: String(localized: "+ 1 ép.", bundle: .app), tint: Ink.ink) {
            libraryStore.setNextEpisode(item.entry, to: item.entry.episodeToPlay + 1)
        }
    }

    @ViewBuilder
    private func platformBadge(for item: WatchlistItem) -> some View {
        if let platform = preferredPlatform(for: item) {
            PlatformBadge(platform: platform)
        } else if libraryStore.preferredPlatformIDs.isEmpty {
            // Sans plateforme déclarée, « hors de tes plateformes » serait faux
            // sur chaque ligne : la place reste tenue, vide.
            Color.clear
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
        } else if item.providerIDs.isEmpty {
            Text(verbatim: "—")
                .planFont(11)
                .foregroundStyle(Ink.ink2)
                .frame(width: 20, height: 20)
                // VoiceOver lisait « tiret ».
                .accessibilityLabel(String(localized: "Sur aucune plateforme", bundle: .app))
        } else {
            // Disponible, mais pas chez vous : le point creux du vocabulaire
            // commun, plutôt qu'un symbole de téléchargement qui ne veut rien
            // dire ici.
            PlanLightOutline(tint: Ink.ink3)
                .frame(width: 20, height: 20)
                .accessibilityLabel(String(localized: "Hors de tes plateformes", bundle: .app))
        }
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
    private func watch(_ item: WatchlistItem) {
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
                    opened = item.entry.mediaItem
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

    /// L'entrée du lien collé : une ligne entre deux filets, comme
    /// l'invitation à déclarer ses plateformes. Ni carte ni bouton plein,
    /// parce qu'elle reste là à chaque visite de la liste.
    private var videoLinkRow: some View {
        Button {
            videoLink = VideoLinkRequest(pastedText: nil)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Ink.ink2)
                    .frame(width: 16)
                    .accessibilityHidden(true)

                Text("Ajouter depuis TikTok", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink)

                Spacer(minLength: 0)
            }
            .frame(minHeight: Metrics.control)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { PlanEdge() }
        }
        .buttonStyle(PressableScaleStyle())
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 4)
        .accessibilityHint(String(localized: "Colle le lien d'une vidéo pour trouver le film dont elle parle.", bundle: .app))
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

/// La croix de retrait, dans l'écriture de la famille.
private struct WatchlistRemoveGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

/// Le logo de la plateforme, ou ses initiales si TMDB n'en fournit pas.
private struct PlatformBadge: View {
    let platform: StreamingPlatform

    var body: some View {
        Group {
            if let url = platform.logoURL {
                PosterImageView(url: url)
            } else {
                Text(platform.shortLabel)
                    .planFont(8, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill))
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .accessibilityLabel(String(localized: "Disponible sur \(platform.name)", bundle: .app))
    }
}
