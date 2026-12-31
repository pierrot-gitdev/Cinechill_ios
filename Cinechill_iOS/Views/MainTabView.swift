//
//  MainTabView.swift
//  Cinechill_iOS
//

import SwiftUI
import StoreKit

struct MainTabView: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var authService: AuthService
    /// Transmis à la feuille des notifications : le profil et la liste des
    /// abonnés qu'elle ouvre le lisent, comme toutes les feuilles de l'app.
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(OnboardingTour.self) private var tour
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(NotificationRouter.self) private var notificationRouter
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    /// Prêtés par `RootView`, qui les a créés bien avant cette vue pour que l'accueil se
    /// charge pendant l'ouverture. Les autres onglets n'étant pas montés au lancement, ils
    /// n'ont rien à gagner à remonter d'un cran.
    private let catalog: MediaCatalog
    private let homeModel: HomeViewModel

    @State private var cineMatchModel = CineMatchViewModel()
    @State private var swipeModel = SwipeDeckViewModel()
    @State private var galleryModel = GalleryViewModel()
    @State private var watchlistModel = WatchlistViewModel()
    @State private var badgesModel = BadgesViewModel()
    /// L'état de la porte pour toute l'application : un artéfact se gagne
    /// ailleurs que dans l'onglet CinéMatch, et doit s'annoncer là où l'on est.
    @State private var doorStore = DoorStore()
    /// La planche lancée depuis l'annonce d'une étape, par-dessus l'onglet.
    @State private var doorGrid: DoorGridRequest?
    /// Le guichet des fenêtres : badges, Porte, feuilles et planches de
    /// Découvrir passent une à la fois, dans l'ordre de `PopupQueue.Kind`.
    @State private var popupQueue = PopupQueue()
    /// Dans Découvrir, ce qu'on débloque s'annonce en haut sans arrêter le deck.
    @State private var toasts = UnlockToasts()
    @State private var selectedTab = 0
    /// Onglets déjà ouverts au moins une fois. Ils restent montés pour garder
    /// leur état — position de scroll, pile de navigation, réponses en cours —
    /// mais ne sont construits qu'à la première visite, pour qu'ouvrir l'app ne
    /// déclenche pas les chargements des quatre autres onglets.
    @State private var mountedTabs: Set<Int> = [0]
    /// De quoi refermer les écrans empilés dans un onglet.
    @State private var tabRoots = TabRoots()
    /// La barre se replie quand on descend dans une page.
    @State private var tabBarFold = TabBarFold()
    @Environment(\.horizontalSizeClass) private var widthClass
    /// Ce qu'une notification a ouvert par-dessus les onglets.
    @State private var notificationSheet: NotificationSheet?
    /// La feuille qui précède la demande d'autorisation d'iOS.
    @State private var notificationPermission = NotificationPermission.shared
    /// Le hall of fame, partagé. Ici pour fêter l'artiste dont tous les films
    /// viennent d'être vus, d'où qu'on ait rangé le dernier.
    @State private var hall = HallOfFameStore.shared
    /// La décision d'onboarding est prise. Avant, un toucher de notification
    /// attend : il ouvrirait une fiche que le parcours recouvrirait aussitôt.
    @State private var tourChecked = false
    /// La zone sûre du bas, sans le clavier : la barre se cale dessus. 34 pt est
    /// celle des iPhone à trait d'accueil, le temps de la première mesure.
    @State private var bottomSafeArea: CGFloat = 34

    private static let tabCount = 5

    init(catalog: MediaCatalog, homeModel: HomeViewModel) {
        self.catalog = catalog
        self.homeModel = homeModel
    }

    var body: some View {
        // Pas de `TabView` : elle impose sa barre native, dont `AppTabBar` a
        // pris toute la charge. Le conteneur reproduit la seule chose qu'elle
        // apportait encore, la persistance de l'état onglet par onglet.
        //
        // Chaque onglet est contraint à la taille exacte du conteneur. Sans ça
        // le `ZStack` prendrait la taille de son plus grand enfant, et un seul
        // onglet au contenu plus large que l'écran suffirait à faire déborder
        // la mise en page de tous les autres.
        // La barre de verre flotte par-dessus : le contenu descend jusqu'au bas
        // de l'écran et défile dessous. Sa place est réservée dans la zone sûre
        // de chaque pile de navigation (`tabBarClearance`, lu par `tabRoot`) :
        // les fonds la recouvrent, les listes et les boutons s'arrêtent
        // au-dessus, sur l'écran racine comme sur ceux qu'on empile.
        ZStack(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack {
                    ForEach(0 ..< Self.tabCount, id: \.self) { tab in
                        if visibleTabs.contains(tab) {
                            content(for: tab)
                                .environment(\.isSelectedTab, selectedTab == tab)
                                .environment(\.tabIndex, tab)
                                .environment(\.tabBarClearance, AppTabBar.clearance(safeArea: bottomSafeArea))
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .opacity(selectedTab == tab ? 1 : 0)
                                .allowsHitTesting(selectedTab == tab)
                                .accessibilityHidden(selectedTab != tab)
                                .zIndex(selectedTab == tab ? 1 : 0)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .background(PlanGround().ignoresSafeArea())

            // Pendant une sélection, ses actions prennent la place des onglets.
            if !isSelecting { tabBar }
        }
        // Pendant l'onboarding, l'application est là, dessous, mais ni le doigt
        // ni VoiceOver ne l'atteignent.
        .accessibilityHidden(tour.isRunning)
        .environment(catalog)
        .environment(badgesModel)
        .environment(doorStore)
        .environment(popupQueue)
        .environment(\.tabRoots, tabRoots)
        .environment(\.tabBarFold, tabBarFold)
        .overlay(alignment: .top) { writeFailureToast }
        .removalToast(announces: true)
        .overlay(alignment: .top) { UnlockToastHost(toasts: toasts) }
        .overlay { celebrationOverlay }
        .overlay { doorOverlay }
        .overlay { onboarding }
        .onChange(of: selectedTab) { _, tab in
            mountedTabs.insert(tab)
            tabBarFold.unfold()
            // « Sauvegarder mes films », due pendant qu'on balayait.
            if libraryStore.hasLoadedGalleryOnce { offerSaveIfDue(libraryStore.galleryFilms.count) }
        }
        // Le compte neuf entre dans l'onboarding avant la première image des
        // onglets : l'accueil se montrait le temps d'une réponse du serveur.
        .onAppear {
            guard authService.takeBrandNew() else { return }
            tour.startBrandNew()
            tourChecked = true
        }
        // Le toucher d'une notification, rejoué dès que l'app peut l'accueillir.
        .onChange(of: notificationRouter.pending, initial: true) { _, _ in
            routeNotificationIfPossible()
        }
        .onChange(of: canRouteNotifications) { _, _ in
            routeNotificationIfPossible()
        }
        // Une bibliothèque qui ne répond pas (hors ligne) ne doit pas retenir
        // un toucher indéfiniment.
        .task {
            try? await Task.sleep(for: .seconds(8))
            tourChecked = true
        }
        // Une fiche, un profil, une liste d'abonnés prennent tout l'écran et se
        // referment par leur retour. L'avis du lendemain reste une feuille à
        // mi-hauteur : c'est une question, pas une page.
        .fullScreenCover(item: notificationPageBinding) { sheet in
            NotificationSheetContent(sheet: sheet)
                .environmentObject(libraryStore)
                .environmentObject(socialStore)
                .environment(catalog)
                .environment(badgesModel)
                .environment(doorStore)
        }
        .fullScreenCover(item: $doorGrid) { request in
            TasteGridSheet(
                kind: request.kind,
                format: request.format,
                onDiscover: {
                    doorGrid = nil
                    selectedTab = 2
                },
                onClose: { _ in doorGrid = nil }
            )
                .environmentObject(libraryStore)
                .environment(doorStore)
        }
        .sheet(item: notificationQuestionBinding) { sheet in
            NotificationSheetContent(sheet: sheet)
                .environmentObject(libraryStore)
                .environmentObject(socialStore)
                .environment(catalog)
                .environment(badgesModel)
                .environment(doorStore)
        }
        .sheet(item: notificationPromptBinding, onDismiss: { popupQueue.finish(.notificationPrompt) }) { moment in
            NotificationPromptSheet(moment: moment)
        }
        // « Sauvegarder mes films », offerte une fois, à 50 films.
        .sheet(isPresented: saveFilmsBinding, onDismiss: { popupQueue.finish(.saveFilms) }) {
            SaveFilmsSheet()
                .environmentObject(authService)
                .onAppear { SaveFilmsPrompt.markOffered() }
        }
        // Chaque annonce demande son tour au guichet. Deux badges d'affilée
        // repassent par lui : le second attend la respiration.
        .onChange(of: badgesModel.currentCelebration?.id, initial: true) { old, new in
            if old != nil { popupQueue.finish(.badge) }
            guard new != nil else { return }
            if isSwiping { announceBadge() } else { popupQueue.request(.badge) }
        }
        .onChange(of: doorStore.celebration, initial: true) { old, new in
            if old != nil { popupQueue.finish(.door) }
            guard new != nil else { return }
            // Une étape de plus se dit en haut. L'ouverture de CinéMatch, elle,
            // garde son plein écran : elle n'arrive qu'une fois.
            if isSwiping, !doorStore.celebrationDoor.unlocked {
                announceDoorStep()
            } else {
                popupQueue.request(.door)
            }
        }
        .onChange(of: hall.celebration?.id, initial: true) { old, new in
            if old != nil { popupQueue.finish(.hallOfFame) }
            guard new != nil else { return }
            if isSwiping { announceHallEntry() } else { popupQueue.request(.hallOfFame) }
        }
        .onChange(of: swipeModel.celebratedMilestone) { _, count in
            if let count { announceMilestone(count) }
        }
        .task(id: popupQueue.current == .hallOfFame ? hall.celebration?.id : nil) {
            guard popupQueue.current == .hallOfFame, let celebration = hall.celebration else { return }
            await celebrate(celebration)
        }
        .task(id: libraryStore.hasLoadedGalleryOnce) { await hall.prepare(libraryStore) }
        .onChange(of: libraryStore.galleryIDs) { _, library in
            guard libraryStore.hasLoadedGalleryOnce else { return }
            hall.galleryChanged(library)
        }
        .onChange(of: notificationPermission.pendingPrompt, initial: true) { _, moment in
            guard moment != nil else {
                popupQueue.withdraw(.notificationPrompt)
                return
            }
            // Écartée parce qu'une autre fenêtre vient de partir : la demande
            // reviendra au prochain moment qui la justifie. Rien ne se pose
            // non plus sur la carte qu'on balaie.
            if selectedTab == 2 || !popupQueue.request(.notificationPrompt) {
                notificationPermission.pendingPrompt = nil
            }
        }
        // « Ce soir ? » et les rappels se réécrivent à chaque départ, sur l'état
        // de la Porte et de la galerie à cet instant ; les rappels tombent au
        // retour, puisqu'on est revenu.
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .background:
                VisitReporter.appDidEnterBackground()
                LocalReminders.appDidEnterBackground(
                    door: doorStore.door,
                    doorKnown: doorStore.hasMeasured || DoorState.cached != nil,
                    galleryFilmCount: libraryStore.hasLoadedGalleryOnce ? libraryStore.galleryFilms.count : 0
                )
            case .active:
                VisitReporter.appDidBecomeActive()
                LocalReminders.appDidBecomeActive()
                // La soirée CinéMatch : celle d'hier s'efface, celle de ce soir
                // revient si iOS avait fermé l'app.
                cineMatchModel.resumeEvening()
                // Les films balayés hors ligne partent dès l'ouverture : ils
                // attendaient qu'on revienne sur Découvrir, et manquaient
                // dans la galerie d'ici là.
                Task { await swipeModel.resumePending() }
                // L'avis du lendemain, dans l'app, à la première ouverture à
                // partir du lendemain 5 h, et une fois encore après « Plus tard ».
                if let item = PendingVerdict.takeDue() {
                    presentNotificationSheet(.verdict(item))
                }
                askForReviewIfDue()
            default:
                break
            }
        }
        // Le seul signal commun à tout ce qui peut débloquer un badge ou
        // faire monter d'une distinction — swipe, fiche film, CinéMatch — c'est la
        // galerie qui grossit. `hasLoadedGalleryOnce` sert à distinguer
        // l'arrivée du tout premier chargement d'un vrai ajout : sans lui, le
        // 0 → N initial se ferait passer pour une avalanche de déblocages.
        .onChange(of: libraryStore.hasLoadedGalleryOnce) { _, loaded in
            if loaded {
                Task { await badgesModel.checkForNewAchievements(libraryStore.badgeFacts) }
                Task { await startTourIfNeeded() }
            } else {
                badgesModel.resetAchievementTracking()
            }
        }
        // Les badges comptent des films : une saison rangée ne doit pas faire
        // croire à un palier franchi.
        .onChange(of: libraryStore.galleryFilms.count) { _, count in
            guard libraryStore.hasLoadedGalleryOnce else { return }
            offerSaveIfDue(count)
            Task { await badgesModel.checkForNewAchievements(libraryStore.badgeFacts) }
        }
        .task {
            // Filet de sécurité : si la galerie était déjà chargée avant que
            // cette vue n'existe, l'`onChange` ci-dessus ne se déclenchera
            // jamais et personne ne serait jamais pris en main, ni aucune
            // référence de badges posée : le premier badge de la session
            // aurait alors servi de référence au lieu d'être fêté.
            if libraryStore.hasLoadedGalleryOnce {
                Task { await badgesModel.checkForNewAchievements(libraryStore.badgeFacts) }
                await startTourIfNeeded()
            }
        }
        // La porte se recompte dès que la bibliothèque bouge : un film vu, un
        // cœur posé. Le compte se fait sur le téléphone, et le serveur n'est
        // appelé que si une étape change d'état (voir `DoorStore`). Le
        // `task(id:)` réunit les changements d'un même instant (une mosaïque
        // range dix films d'un coup). Il attendait 1,2 s sans changement :
        // en balayant vite, l'étape gagnée ne s'annonçait qu'à la pause.
        .task(id: doorSignature) {
            guard libraryStore.hasLoadedGalleryOnce else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await doorStore.libraryChanged(libraryStore.galleryItems)
        }
    }

    private var isSelecting: Bool {
        (selectedTab == 3 && galleryModel.isSelecting) || (selectedTab == 4 && watchlistModel.isSelecting)
    }

    /// La barre et la nuit derrière elle. Le clavier passe devant, il ne les
    /// pousse pas. CinéMatch a son propre bas d'écran (le sol du salon, la
    /// salle) : la nuit bleue de l'app y ferait une bande d'une autre couleur.
    private var tabBar: some View {
        ZStack(alignment: .bottom) {
            TabBarFade()
                .opacity(selectedTab == 1 ? 0 : 1)
            AppTabBar(
                selectedTab: selectedTab, onSelect: selectFromBar,
                // Sur grand écran, la barre ne cache presque rien : elle reste
                // entière, et les cinq onglets restent à portée.
                isFolded: tabBarFold.isFolded && !widthClass.isWide, onUnfold: tabBarFold.unfold
            )
                .offset(y: AppTabBar.drop(safeArea: bottomSafeArea))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomSafeArea = $0 }
                .allowsHitTesting(false)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var saveFilmsBinding: Binding<Bool> {
        Binding(
            get: { popupQueue.current == .saveFilms },
            set: { shown in if !shown { popupQueue.finish(.saveFilms) } }
        )
    }

    /// Demande son tour au guichet. Écartée parce qu'une autre fenêtre vient
    /// de partir, elle se représentera au film suivant : rien n'est marqué
    /// tant qu'elle ne s'est pas montrée.
    ///
    /// Jamais sur Découvrir : elle montait sur la carte au 50e film, devant la
    /// fête de l'étape gagnée. Elle attend qu'on change d'onglet.
    private func offerSaveIfDue(_ count: Int) {
        guard !tour.isRunning, selectedTab != 2,
              SaveFilmsPrompt.isDue(filmCount: count, isAnonymous: authService.isAnonymous)
        else { return }
        popupQueue.request(.saveFilms)
    }

    /// Une écriture de la bibliothèque qui n'a pas abouti. Le bouton touché est
    /// déjà revenu à son état d'avant : ce mot dit pourquoi, quel que soit
    /// l'onglet d'où elle est partie.
    @ViewBuilder
    private var writeFailureToast: some View {
        if let failure = libraryStore.writeFailure {
            PlanToast(
                title: String(localized: "Pas enregistré", bundle: .app),
                destination: String(localized: "Vérifie ta connexion et réessaie.", bundle: .app),
                showsMark: false
            ) {
                libraryStore.acknowledgeWriteFailure(failure)
            }
            .id(failure)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 10)
            .task(id: failure) {
                // Le toast se tait pour ne pas doubler l'annonce du deck ; un
                // échec, lui, n'est annoncé par personne d'autre.
                AccessibilityNotification.Announcement(
                    String(localized: "Pas enregistré. Vérifie ta connexion et réessaie.", bundle: .app)
                ).post()
            }
        }
    }

    /// La demande d'autorisation des notifications, à son tour seulement.
    private var notificationPageBinding: Binding<NotificationSheet?> {
        Binding(
            get: { notificationSheet.flatMap { $0.isQuestion ? nil : $0 } },
            set: { if $0 == nil { notificationSheet = nil } }
        )
    }

    private var notificationQuestionBinding: Binding<NotificationSheet?> {
        Binding(
            get: { notificationSheet.flatMap { $0.isQuestion ? $0 : nil } },
            set: { if $0 == nil { notificationSheet = nil } }
        )
    }

    private var notificationPromptBinding: Binding<NotificationPermission.Moment?> {
        Binding(
            get: { popupQueue.current == .notificationPrompt ? notificationPermission.pendingPrompt : nil },
            set: { if $0 == nil { notificationPermission.pendingPrompt = nil } }
        )
    }

    /// Ce qui, dans la bibliothèque, peut faire bouger un artéfact.
    private var doorSignature: String {
        // Les deux Portes se mesurent du même appel : une saison qui entre fait
        // avancer celle des séries, un film celle des films.
        let gallery = libraryStore.galleryFilms.count
        let watchlist = libraryStore.watchlistFilms.count
        let seasons = libraryStore.galleryItems.count - gallery
        let queued = libraryStore.watchlistItems.count - watchlist
        let lovedSeasons = libraryStore.galleryItems.filter { $0.isSeason && $0.isLoved }.count
        // Les « Pas aimé » aussi : l'étape des déceptions en dépend.
        let disliked = libraryStore.galleryItems.filter { $0.dislikedAt != nil }.count
        return "\(gallery)-\(libraryStore.lovedCount)-\(watchlist)-\(seasons)-\(lovedSeasons)-\(queued)-\(disliked)"
    }

    // MARK: - L'onboarding

    private func startTourIfNeeded() async {
        await tour.startIfNeeded(
            galleryCount: libraryStore.galleryFilms.count,
            watchlistCount: libraryStore.watchlistFilms.count
        )
        tourChecked = true
    }

    // MARK: - Les notifications

    private var canRouteNotifications: Bool {
        tourChecked && !tour.isRunning
    }

    /// Une destination de notification devient un onglet, une feuille, ou le
    /// panneau des recommandations de l'en-tête.
    private func routeNotificationIfPossible() {
        guard canRouteNotifications, let destination = notificationRouter.consume() else { return }
        // Une feuille ou un plein écran ouvert ailleurs (le profil, une
        // recommandation en cours) cachait la destination, ou empêchait la
        // feuille de la notification de se présenter. Il se ferme d'abord.
        guard !dismissForeignPresentation() else {
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                route(destination)
            }
            return
        }
        route(destination)
    }

    private func route(_ destination: NotificationRouter.Destination) {
        switch destination {
        case .suggestions:
            showTab(0)
            notificationRouter.requestPanel()
        case .cinematch:
            showTab(1)
        case .decouvrir:
            showTab(2)
        case .watchlist:
            watchlistModel.showList()
            showTab(4)
        case .profile(let uid):
            presentNotificationSheet(.profile(uid: uid))
        case .item(let item):
            presentNotificationSheet(.item(item, asksVerdict: false))
        case .verdict(let item):
            presentNotificationSheet(.item(item, asksVerdict: true))
        case .followers:
            presentNotificationSheet(.followers)
        }
    }

    /// Ferme ce qui est présenté par-dessus les onglets, sauf la feuille d'une
    /// notification précédente, que `presentNotificationSheet` remplace
    /// lui-même. Vrai si quelque chose se ferme.
    private func dismissForeignPresentation() -> Bool {
        guard notificationSheet == nil,
              let root = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
                .first?.rootViewController,
              root.presentedViewController != nil
        else { return false }
        root.dismiss(animated: true)
        return true
    }

    /// Un appui sur la barre mène toujours à l'écran principal de l'onglet,
    /// qu'on y soit déjà ou qu'on vienne d'un autre.
    ///
    /// CinéMatch fait une différence : ses étapes sont une soirée en cours, pas
    /// des écrans empilés. Passer voir sa galerie et revenir la garde ; seul un
    /// appui quand on y est déjà la quitte.
    private func selectFromBar(_ tab: Int) {
        let isAlreadyThere = tab == selectedTab
        tabRoots.returnToRoot(of: tab, animated: isAlreadyThere && !reduceMotion)
        if isAlreadyThere, tab == 1, cineMatchModel.step != .home {
            cineMatchModel.backToHome()
        }
        selectedTab = tab
    }

    /// L'onglet que demande une notification, à son écran principal : laissé
    /// sur une fiche, il la montrait à la place de ce qu'on venait voir.
    private func showTab(_ tab: Int) {
        notificationSheet = nil
        tabRoots.returnToRoot(of: tab, animated: false)
        mountedTabs.insert(tab)
        selectedTab = tab
    }

    /// L'avis sur l'App Store, une semaine après la création du compte : au
    /// retour dans l'app, une fois l'écran posé. Jamais par-dessus l'onboarding,
    /// une autre fenêtre ou une feuille ouverte par une notification ; la
    /// demande attend alors l'ouverture suivante.
    private func askForReviewIfDue() {
        guard AppReviewPrompt.isDue else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard AppReviewPrompt.isDue,
                  !tour.isRunning, !popupQueue.isBusy, notificationSheet == nil else { return }
            AppReviewPrompt.markAsked()
            requestReview()
        }
    }

    /// Une seconde notification touchée pendant qu'une première feuille est
    /// ouverte la remplace : iOS ne présente pas deux feuilles à la fois, on
    /// laisse donc la première partir.
    private func presentNotificationSheet(_ sheet: NotificationSheet) {
        guard notificationSheet != nil else {
            notificationSheet = sheet
            return
        }
        notificationSheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            notificationSheet = sheet
        }
    }

    /// L'onboarding, par-dessus tout, barre d'onglets comprise. À la fin, il
    /// descend et découvre Découvrir, déjà sélectionné dessous : on arrive là
    /// où la galerie se remplit, sans transition de plus.
    @ViewBuilder
    private var onboarding: some View {
        if tour.isRunning {
            OnboardingFlowView(tour: tour) {
                selectedTab = 2
                mountedTabs.insert(2)
                withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.5)) { tour.finish() }
            }
            .environmentObject(libraryStore)
            .environment(catalog)
            // Mouvement réduit : le parcours s'efface au lieu de descendre.
            .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            .zIndex(20)
        }
    }

    // MARK: - Chrome

    @ViewBuilder
    private var celebrationOverlay: some View {
        if popupQueue.current == .badge, let celebration = badgesModel.currentCelebration {
            AchievementCelebrationOverlay(
                celebration: celebration,
                onEquip: {
                    if case .badge(let badge, _) = celebration {
                        libraryStore.setDisplayedBadge(badge.id)
                    }
                    withAnimation(.easeOut(duration: 0.22)) {
                        badgesModel.dismissCurrentCelebration()
                    }
                },
                onDismiss: {
                    withAnimation(.easeOut(duration: 0.22)) {
                        badgesModel.dismissCurrentCelebration()
                    }
                }
            )
            .id(celebration.id)
            .transition(.opacity)
            .zIndex(10)
        }
    }

    // MARK: - Les annonces de Découvrir

    private var isSwiping: Bool { selectedTab == 2 && !tour.isRunning }

    private func announceBadge() {
        guard let celebration = badgesModel.currentCelebration else { return }
        switch celebration {
        case .badge(let badge, _):
            toasts.show(UnlockNotice(
                id: celebration.id, art: .badge(badge),
                title: String(localized: "Nouveau badge", bundle: .app), detail: badge.name
            ))
        case .distinction(let distinction):
            toasts.show(UnlockNotice(
                id: celebration.id, art: .distinction(distinction),
                title: distinction.citation, detail: distinction.label
            ))
        }
        badgesModel.dismissCurrentCelebration()
    }

    private func announceDoorStep() {
        guard let key = doorStore.celebration else { return }
        let door = doorStore.celebrationDoor
        let format: MediaFormat = door.series ? .series : .film
        let done = door.litCount <= 1
            ? String(localized: "\(door.litCount) étape sur \(door.stepCount)", bundle: .app)
            : String(localized: "\(door.litCount) étapes sur \(door.stepCount)", bundle: .app)
        toasts.show(UnlockNotice(
            id: "door-\(format.rawValue)-\(key.rawValue)", art: .door(key),
            title: String(localized: "\(key.displayName(series: door.series)) : c'est fait.", bundle: .app),
            detail: done,
            open: {
                doorStore.post(.showDoor(format))
                selectedTab = 1
            }
        ))
        doorStore.dismissCelebration()
    }

    private func announceHallEntry() {
        guard let celebration = hall.celebration, let first = celebration.entries.first else { return }
        toasts.show(UnlockNotice(
            id: "hall-\(celebration.id)", art: .artist(first.artist),
            title: celebration.entries.count == 1
                ? String(localized: "\(first.artist.name) entre dans ton hall of fame", bundle: .app)
                : String(localized: "\(celebration.entries.count) artistes entrent dans ton hall of fame", bundle: .app),
            open: { presentNotificationSheet(.hallOfFame) }
        ))
        hall.dismissCelebration()
    }

    private func announceMilestone(_ count: Int) {
        toasts.show(UnlockNotice(
            id: "milestone-\(count)", art: .count,
            title: swipeModel.format == .series
                ? String(localized: "\(count) séries ajoutées à ta galerie", bundle: .app)
                : String(localized: "\(count) films ajoutés à ta galerie", bundle: .app),
            detail: String(localized: "Depuis que tu balaies ce soir.", bundle: .app)
        ))
        swipeModel.celebratedMilestone = nil
    }

    /// L'artéfact gagné, annoncé où que l'on soit.
    ///
    /// Il attend son tour au guichet : la galerie qui grossit peut déclencher
    /// un badge et une étape d'un même geste, et l'étape passe la première.
    @ViewBuilder
    private var doorOverlay: some View {
        if popupQueue.current == .door, let key = doorStore.celebration {
            let format: MediaFormat = doorStore.celebrationDoor.series ? .series : .film
            DoorCelebrationOverlay(
                door: doorStore.celebrationDoor,
                unlocked: key,
                onDismiss: dismissDoorCelebration,
                onShowDoor: {
                    dismissDoorCelebration()
                    doorStore.post(.showDoor(format))
                    selectedTab = 1
                },
                onStartStep: { step in
                    dismissDoorCelebration()
                    doorGrid = DoorGridRequest(step, format: format)
                }
            )
            .id(key)
            .transition(.opacity)
            .zIndex(11)
        }
    }

    /// Un artiste entre dans le hall, par-dessus l'écran où l'on est.
    private func celebrate(_ celebration: HallCelebration) async {
        let wasShown = await TopPresenter.present(
            HallCelebrationView(
                celebration: celebration,
                neighbors: hall.entries.reversed().filter { !celebration.id.contains($0.id) }.prefix(2).map(\.artist),
                library: libraryStore.galleryItems,
                onShowHall: {
                    Task {
                        await TopPresenter.dismissTop()
                        hall.dismissCelebration()
                        // Le hall prend la place de ce qui était ouvert.
                        if dismissForeignPresentation() { try? await Task.sleep(for: .milliseconds(450)) }
                        presentNotificationSheet(.hallOfFame)
                    }
                },
                onLater: {
                    Task {
                        await TopPresenter.dismissTop()
                        hall.dismissCelebration()
                    }
                }
            )
            .environment(\.locale, AppLanguage.current.locale)
        )
        // Rien n'a pu s'afficher : son entrée est acquise, le guichet se libère.
        if !wasShown { hall.dismissCelebration() }
    }

    private func dismissDoorCelebration() {
        withAnimation(.easeOut(duration: 0.22)) {
            doorStore.dismissCelebration()
        }
    }

    /// L'onglet sélectionné est monté dans la même passe de rendu que sa
    /// sélection, sans attendre le `onChange` — sinon il manquerait une frame.
    private var visibleTabs: Set<Int> {
        mountedTabs.union([selectedTab])
    }

    @ViewBuilder
    private func content(for tab: Int) -> some View {
        switch tab {
        case 0:
            HomeView(homeModel: homeModel)
        case 1:
            CineMatchView(
                viewModel: cineMatchModel,
                selectedTab: $selectedTab
            )
        case 2:
            SwipeDeckView(model: swipeModel, selectedTab: $selectedTab)
        case 3:
            GalleryView(model: galleryModel, selectedTab: $selectedTab)
        default:
            WatchlistView(model: watchlistModel, selectedTab: $selectedTab)
        }
    }
}
