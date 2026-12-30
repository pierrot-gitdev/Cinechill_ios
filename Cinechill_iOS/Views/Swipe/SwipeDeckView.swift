//
//  SwipeDeckView.swift
//  Cinechill_iOS
//

import SwiftUI

struct SwipeDeckView: View {
    @Bindable var model: SwipeDeckViewModel
    @Binding var selectedTab: Int

    @EnvironmentObject private var authService: AuthService
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var profileStore: UserProfileStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(BadgesViewModel.self) private var badgesModel
    @Environment(MediaCatalog.self) private var catalog
    @Environment(DoorStore.self) private var doorStore
    /// Le guichet des fenêtres (voir `PopupQueue`) : une à la fois.
    @Environment(PopupQueue.self) private var popupQueue
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private static let deckHorizontalInset: CGFloat = 26
    private static let deckVerticalInset: CGFloat = 12
    /// Débord vers le bas des deux cartes empilées sous celle du dessus.
    private static let backingCardsOverhang: CGFloat = 24
    /// La proportion de la carte. Plus haute qu'une affiche, qui est en 2:3 :
    /// la plaque de légende prend le bas, l'affiche tient dans ce qui reste à
    /// ses propres proportions. Resserrer la carte sur l'affiche ne la
    /// grandirait pas : le titre se replierait sur plus de lignes, la plaque
    /// monterait d'autant, et l'affiche perdrait plus qu'elle ne gagne.
    private static let posterRatio: CGFloat = 1.5
    /// L'écart de position et d'échelle d'un cran de pile à l'autre.
    private static let deckStep: CGFloat = 12
    private static let deckScaleStep: CGFloat = 0.05

    /// La légende grandit avec le texte : sa place aussi.
    @ScaledMetric(relativeTo: .body) private var plateReserve = SwipeCardView.plateHeight

    @State private var drag: CGSize = .zero
    /// Vrai tant que le doigt tient la carte. iOS le remet à faux même quand il
    /// reprend le toucher pour lui (appel, centre de contrôle), ce dont
    /// `onEnded` ne dit rien.
    @GestureState private var isDragging = false
    /// Le geste en cours : sa direction, son verrou, la réponse désignée.
    @State private var gesture: SwipeGestureTracker?
    /// Le point de toucher du geste en cours. Un geste interrompu par iOS ne
    /// reçoit jamais sa fin : un autre départ dit qu'il faut repartir de zéro.
    @State private var gestureStart: CGPoint = .zero
    /// Relit la réponse quand le doigt s'immobilise dessus.
    @State private var settleTask: Task<Void, Never>?
    /// La colonne des trois réponses : sa place, fixée au verrouillage, et la
    /// réponse allumée. Elle les garde le temps de s'effacer.
    @State private var answerLayout: SwipeAnswerLayout?
    @State private var litAnswer: SwipeAnswer?
    @State private var showsAnswers = false
    /// La plaque de la carte de tête, synopsis fermé.
    @State private var plate: PlateMeasure?
    /// Le deck dans l'écran : le geste se mesure dans l'écran, la colonne se
    /// pose sur la carte, qui est au milieu du deck.
    @State private var deckFrame: CGRect = .zero
    /// Le doigt est posé sur la carte de tête, avant même d'avoir bougé.
    @State private var isPressing = false
    /// Le rappel des trois issues, joué à chaque arrivée sur l'écran.
    @State private var showsReminder = false
    /// Incrémenté à chaque arrivée : c'est lui qui relance le rappel, et qui
    /// annule celui d'une arrivée précédente resté en cours.
    @State private var arrival = 0
    /// Le doigt s'est posé sur la moitié haute de la carte — c'est ce qui
    /// détermine autour de quel bord elle pivote.
    @State private var grabbedHigh = true
    /// Ramené sur la carte suivante après une décision prise par VoiceOver.
    @AccessibilityFocusState private var isCardFocused: Bool
    @State private var departing: [DepartingCard] = []
    /// L'accusé de réception du dernier classement. Un seul à la fois : le
    /// suivant remplace le précédent plutôt que de s'empiler, sinon swiper vite
    /// remplirait le bas de l'écran d'une file de plaques.
    @State private var toast: ToastMark?
    /// Le retour d'une carte annulée : elle rentre par le bord d'où elle est
    /// sortie, elle ne réapparaît pas au centre.
    @State private var returnOffset: CGSize = .zero
    @State private var returnAngle: Double = 0
    @State private var lastCommitted: SwipeDirection?
    @State private var isSynopsisOpen = false
    /// La carte dont on lit le résumé entier.
    @State private var readingCard: SwipeCard?
    /// La bande-annonce de la carte de tête : sa recherche, puis sa clé
    /// YouTube quand elle joue.
    @State private var trailer: SwipeTrailerState = .idle
    @State private var trailerTask: Task<Void, Never>?
    @State private var playingTrailer: String?
    @State private var showProfile = false
    /// L'aide aux gestes — voir `SwipeGuideOverlay`.
    @State private var showGuide = false
    /// La saga proposée après un « vu », s'il y en a une.
    @State private var sagaOffer: SagaOffer?
    /// Les sagas déjà proposées depuis l'ouverture de l'onglet. Une saga ne se
    /// propose qu'une fois : passé le premier refus, ses opus partent en
    /// retrait côté serveur et ne reviennent plus la poser.
    @State private var offeredSagas: Set<String> = []

    /// L'aide s'ouvre d'elle-même à la première venue, et une seule fois : elle
    /// reste à un tap dans le plafond pour tout le reste de la vie de
    /// l'application.
    @AppStorage(SwipeGuideOverlay.seenKey) private var guideSeen = false

    /// Le rappel du coup de cœur. La planche des gestes ne s'ouvre qu'une fois,
    /// et le double tap est le seul geste qu'on ne devine pas : on le rappelle
    /// sur la carte à qui range des films vus à la file sans jamais en adorer
    /// un. Une fois par jour au plus, et plus du tout une fois l'habitude prise
    /// de dire ce qu'on adore, au double tap ou dans le geste.
    @AppStorage("swipe.loveHint.doubleTaps") private var lovesInDeck = 0
    @AppStorage("swipe.loveHint.day") private var loveHintDay = ""
    @State private var seenWithoutLove = 0
    @State private var showsLoveHint = false
    private static let loveHintStreak = 8
    private static let loveHintRetiredAfter = 5

    /// La planche des coups de cœur — voir `TasteGridSheet`. Elle s'ajoute au
    /// rappel, qu'elle ne remplace pas : le rappel apprend le geste, la planche
    /// rattrape les cœurs que le geste a laissé passer.
    @State private var loveGrid: TasteGridKind?
    @State private var cardsSinceLoveGrid = 0
    /// Films en galerie avant la première planche des coups de cœur : en
    /// dessous, un retard n'est que du bruit.
    private static let loveGridMinimumGallery = 15
    /// Films en galerie avant la première planche des déceptions : en dessous,
    /// la carte des goûts n'a pas assez de « oui » pour qu'un « non » corrige
    /// quoi que ce soit.
    private static let deceptionGridMinimumGallery = 30
    /// Le retard qui fait poser la question, en part de l'étape : un cœur sur
    /// six, deux films à revoir sur douze.
    private static let lovedMinimumLag = 1.0 / 6
    private static let dislikedMinimumLag = 2.0 / 12
    /// En dessous, la planche aurait trop peu de films à proposer.
    private static let loveGridMinimumEntries = 6
    /// Ce qui s'efface quand un autre compte se connecte : ses paliers fêtés
    /// et les planches déjà proposées ne sont pas ceux du suivant.
    static var accountScopedKeys: [String] {
        TasteGridSheet.accountScopedKeys + MediaFormat.allCases.map { goalMilestonesKey($0) }
    }

    private static func goalMilestonesKey(_ format: MediaFormat) -> String {
        "swipe.goalMilestones.\(format.rawValue)"
    }

    /// Le nombre de films à annoncer quand un palier de la galerie est franchi,
    /// tant que CinéMatch est fermé.
    @State private var goalMilestone: Int?
    /// Le détail des étapes de la Porte, ouvert depuis la jauge.
    @State private var showDoorSteps = false
    /// L'étape choisie dans ce détail, ouverte une fois la feuille refermée.
    @State private var stepToStart: DoorArtifactKey?
    @State private var doorGrid: DoorGridRequest?
    /// La série balayée à droite qui attend « Tu en es où ? ».
    @State private var pendingQuestion: SeriesQuestion?
    /// Les feuilles de saga des films cochés dans une mosaïque, en attente.
    @State private var queuedSagaOffers: [SagaOffer] = []
    /// Films ou séries : le réglage que Découvrir partage avec CinéMatch.
    @AppStorage(MediaFormat.storageKey) private var formatRaw = MediaFormat.film.rawValue

    private var format: MediaFormat { MediaFormat(rawValue: formatRaw) ?? .film }

    var body: some View {
        NavigationStack {
            ZStack {
                PlanGround().ignoresSafeArea()

                VStack(spacing: 0) {
                    statusBar
                    goalLine
                    deckArea
                }
            }
            .safeAreaInset(edge: .top) {
                AppHeaderView(title: String(localized: "Découvrir", bundle: .app), onProfileTap: { showProfile = true })
            }
            .navigationBarHidden(true)
            .tabRoot()
            .overlay { milestoneOverlay }
            .overlay { goalMilestoneOverlay }
            .overlay { guideOverlay }
            .trailerTheater($playingTrailer)
            .sheet(item: $readingCard) { card in
                SwipeSynopsisSheet(title: card.title, overview: card.overview ?? "")
            }
            .fullScreenCover(isPresented: $showProfile) {
                ProfileView(badgesModel: badgesModel)
                    .environmentObject(profileStore)
                    .environmentObject(libraryStore)
                    .environmentObject(authService)
                    .environmentObject(socialStore)
            }
            .sheet(isPresented: $showDoorSteps, onDismiss: {
                guard let key = stepToStart else { return }
                stepToStart = nil
                openDoorGrid(key)
            }) {
                let door = doorStore.door(for: format)
                DoorStepsSheet(progress: doorProgress(door), door: door) { key in
                    stepToStart = key
                    showDoorSteps = false
                }
            }
            // La planche enchaîne les pages jusqu'à l'étape faite, comme
            // depuis la Porte : on l'a demandée.
            .fullScreenCover(item: $doorGrid) { request in
                TasteGridSheet(kind: request.kind, format: request.format, judgedIDs: model.judgedIDs) { _ in
                    doorGrid = nil
                }
                .environmentObject(libraryStore)
                .environment(doorStore)
            }
            .sheet(item: seriesQuestionBinding, onDismiss: { popupQueue.finish(.seriesWhere) }) { question in
                SeriesWhereSheet(question: question, onSaved: seriesAnswered)
            }
            // La feuille ne coupe pas le rythme : le balayage est déjà
            // tranché, la carte déjà partie, et la carte suivante est déjà en
            // place derrière. Deux feuilles d'affilée sont par ailleurs très
            // improbables — les cartes issues de la règle de saga portent
            // toutes la même source, que l'ordonnancement du lot écarte les
            // unes des autres.
            .sheet(item: $sagaOffer, onDismiss: {
                popupQueue.finish(.saga)
                // La feuille suivante d'une mosaïque attend que le guichet ait
                // respiré : demandée tout de suite, elle serait écartée.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    presentNextQueuedSaga()
                }
            }) { offer in
                SagaSheet(offer: offer, onClose: { sagaOffer = nil })
                    .environmentObject(libraryStore)
            }
            // La mosaïque attend son tour : derrière la planche des gestes à
            // la première venue, derrière une feuille de saga ouverte.
            //
            // Les deux prennent tout l'écran. Celle de départ, juste après
            // l'onboarding, n'a pas de retour : c'est la suite du parcours. La
            // relance, en plein deck, se referme par son retour.
            .fullScreenCover(item: gridBinding(.start), onDismiss: { popupQueue.finish(.startGrid) }) { kind in
                ProbeGridSheet(kind: kind, excludedIDs: model.knownIDs) { families, ticked in
                    model.gridRequest = nil
                    model.gridDidFinish(seenFamilies: families)
                    offerSagasAfterGrid(ticked)
                }
            }
            .fullScreenCover(item: gridBinding(.relance), onDismiss: { popupQueue.finish(.relanceGrid) }) { kind in
                ProbeGridSheet(kind: kind, excludedIDs: model.knownIDs) { families, ticked in
                    model.gridRequest = nil
                    model.gridDidFinish(seenFamilies: families)
                    offerSagasAfterGrid(ticked)
                }
            }
            // Les coups de cœur attendent leur tour derrière tout le reste :
            // ils ne sont jamais urgents.
            .fullScreenCover(item: loveGridBinding, onDismiss: { popupQueue.finish(.loveGrid) }) { kind in
                // La même planche que celle de la Porte, en une page : on est
                // venu balayer.
                TasteGridSheet(kind: kind, singlePage: true, judgedIDs: model.judgedIDs) { _ in
                    loveGrid = nil
                }
                .environmentObject(libraryStore)
                .environment(doorStore)
            }
        }
        .task {
            model.prepare(format: format)
            model.syncLibrary(libraryIDs)
            // Le répertoire des genres ne conditionne pas le deck : la légende
            // s'écrira sans son genre plutôt que de retarder la première carte.
            Task { await catalog.loadIfNeeded() }
            // En parallèle du chargement, jamais devant : la planche doit
            // s'ouvrir pendant que le deck se remplit derrière elle, et non
            // retarder de 280 ms la première carte.
            Task { await openGuideOnFirstVisit() }
            await model.start()
        }
        .onChange(of: libraryIDs) { _, ids in
            model.syncLibrary(ids)
        }
        .onChange(of: model.pendingSheet) { _, sheet in
            guard sheet != nil else { return }
            presentPendingSheetIfIdle()
        }
        // Les mosaïques et le palier de la session naissent dans le modèle :
        // ils demandent leur tour ici.
        .onChange(of: model.gridRequest, initial: true) { old, new in
            if let old { popupQueue.finish(old == .start ? .startGrid : .relanceGrid) }
            if let new { popupQueue.request(new == .start ? .startGrid : .relanceGrid) }
        }
        .onChange(of: model.celebratedMilestone) { old, new in
            if old != nil { popupQueue.finish(.sessionMilestone) }
            // Un palier de session ne vaut qu'à l'instant : l'écran pris, il se
            // perd.
            if new != nil, !popupQueue.request(.sessionMilestone) {
                model.celebratedMilestone = nil
            }
        }
        // L'interrupteur a pu basculer ici ou dans CinéMatch : le deck suit.
        .onChange(of: formatRaw) { _, _ in
            toast = nil
            // Les cartes de séries ne comptent pas pour les planches de films.
            cardsSinceLoveGrid = 0
            Task { await model.setFormat(format) }
        }
        // Une autre carte en tête : la recherche de la précédente s'arrête, et
        // sa vidéo ne s'ouvre pas sur la suivante.
        .onChange(of: model.topCard?.id) { _, _ in resetTrailer() }
        .onChange(of: isDragging) { _, isHeld in
            if !isHeld { recoverInterruptedGesture() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else {
                // Ce qui n'était pas parti avant la fermeture, ou avant un
                // relancement, repart au retour.
                Task { await model.resumePending() }
                return
            }
            // iOS suspend l'app sitôt quittée : sans ce délai, l'envoi de la
            // dernière décision s'arrêtait en route.
            let grace = BackgroundTask()
            grace.begin(name: "swipes")
            Task {
                await model.flushPending()
                grace.end()
            }
        }
        // L'onglet reste monté quand on le quitte (voir `MainTabView`), donc
        // `onDisappear` ne suffit pas : c'est le changement d'onglet qui dit
        // qu'il faut envoyer la décision restée en main. L'aide, elle, appartient
        // à cet écran et n'a pas à attendre derrière un autre.
        .onChange(of: selectedTab) { _, tab in
            // L'arrivée sur l'onglet est le seul moment où la planche peut
            // s'ouvrir. Le `.task` de la vue ne suffit pas : l'onglet reste
            // monté une fois quitté, donc il ne se rejoue jamais — et c'est
            // précisément par une arrivée que l'onboarding se termine,
            // puisqu'il dépose ici en se refermant.
            guard tab != 2 else {
                Task { await openGuideOnFirstVisit() }
                arrival &+= 1
                return
            }
            closeGuide()
            resetTrailer()
            playingTrailer = nil
            queuedSagaOffers = []
            Task { await model.flushPending() }
        }
        // Au tout premier lancement, l'écran arrive avant ses cartes : la
        // requête tourne encore, il n'y a pas de carte de tête, donc pas de
        // boussole à montrer — et les cinq secondes s'écoulaient dans le vide.
        // L'apparition de la première carte vaut donc arrivée, au même titre
        // qu'un retour sur l'onglet.
        .onChange(of: model.cards.isEmpty) { wasEmpty, isEmpty in
            guard wasEmpty, !isEmpty else { return }
            arrival &+= 1
        }
        // `.task(id:)` annule le rappel de l'arrivée précédente avant de jouer
        // le suivant : sans ça, deux allers-retours rapides sur l'onglet
        // laisseraient deux comptes à rebours se marcher dessus.
        .task(id: arrival) { await playReminder() }
        .onDisappear {
            Task { await model.flushPending() }
        }
    }

    // MARK: - Bandeau de session

    private var statusBar: some View {
        HStack(spacing: 14) {
            // L'interrupteur prend la place du compte de session : ce qu'on
            // remplit compte plus que ce qu'on a fait depuis l'ouverture.
            FormatSwitch()

            Spacer()

            if model.canUndo {
                Button {
                    undo()
                } label: {
                    // « Revenir », pas « Annuler » : la clé « Annuler » sert aussi
                    // aux feuilles, et l'anglais lisait « Cancel » pour « Undo ».
                    Text("Revenir", bundle: .app)
                        .planFont(12)
                        .foregroundStyle(Ink.ink2)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                        }
                        .contentShape(Rectangle().inset(by: -15))
                }
                .buttonStyle(PressableScaleStyle())
                .transition(.opacity)
                // Le libellé commence par le mot affiché : Contrôle vocal
                // retrouve le bouton par ce qu'on lit, « Revenir ».
                .accessibilityLabel(String(localized: "Revenir à la carte précédente", bundle: .app))
            }

            helpButton
        }
        .frame(minHeight: 34)
        .padding(.horizontal, Metrics.margin)
        // L'écart sous le filet de l'en-tête, le même que dans CinéMatch :
        // collé au filet, l'interrupteur se lisait comme une part du plafond.
        .padding(.top, 12)
        .animation(Metrics.shift, value: model.addedThisSession)
        .animation(Metrics.shift, value: model.canUndo)
    }

    // MARK: - Le but

    /// La Porte du format, sous le bandeau tant qu'elle est fermée.
    ///
    /// Découvrir sert à ouvrir CinéMatch : la jauge dit à quelle étape on en
    /// est, et propose sur place celles qui se font sans balayer.
    @ViewBuilder
    private var goalLine: some View {
        let door = doorStore.door(for: format)
        if !door.unlocked, door.artifact(.memoire) != nil {
            DoorProgressLine(
                progress: doorProgress(door),
                onOpen: {
                    Haptics.impact(.light, intensity: 0.6)
                    showDoorSteps = true
                },
                onStart: openDoorGrid
            )
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 8)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    /// Les comptes montrés : la galerie du téléphone, carte en main comprise.
    /// Ceux du serveur retardent d'un balayage.
    private func doorProgress(_ door: DoorState) -> DoorProgress {
        let steps = door.keys.compactMap { key -> DoorProgress.Step? in
            guard let artifact = door.artifact(key) else { return nil }
            let current = switch key {
            case .memoire: libraryStore.hasLoadedGalleryOnce ? localMemoryCount : artifact.current
            case .coeur, .deceptions: tasteCount(artifact)
            case .eventail: artifact.current
            }
            return DoorProgress.Step(
                key: key, current: current, target: artifact.target,
                isDone: artifact.done || (artifact.target > 0 && current >= artifact.target)
            )
        }
        return DoorProgress(series: door.series, steps: steps)
    }

    private func openDoorGrid(_ key: DoorArtifactKey) {
        Haptics.impact(.light, intensity: 0.7)
        doorGrid = DoorGridRequest(key, format: format)
    }

    // MARK: - « Tu en es où ? »

    /// La feuille attend son tour au guichet, après le départ de la carte.
    private func askWhere(_ card: SwipeCard, answer: SwipeAnswer) {
        model.holdForSeriesAnswer()
        lastCommitted = nil
        pendingQuestion = SeriesQuestion(card: card, answer: answer)
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            popupQueue.request(.seriesWhere)
        }
    }

    private var seriesQuestionBinding: Binding<SeriesQuestion?> {
        Binding(
            get: { popupQueue.current == .seriesWhere ? pendingQuestion : nil },
            set: { if $0 == nil { cancelSeriesQuestion() } }
        )
    }

    private func seriesAnswered(_ decisions: [PendingSwipe]) {
        model.sessionMilestonesEnabled = memoryIsDone
        pendingQuestion = nil
        model.seriesAnswered(decisions)
        if decisions.contains(where: { $0.decision == .seen }) {
            checkGoalMilestone()
        }
    }

    /// Feuille baissée sans réponse : la carte rentre par où elle est sortie.
    private func cancelSeriesQuestion() {
        guard let question = pendingQuestion else { return }
        pendingQuestion = nil
        if reduceMotion {
            model.restore(question.card)
        } else {
            returnOffset = Self.returnOrigin(for: .right)
            returnAngle = Self.returnAngle(for: .right)
            departing.removeAll { $0.card.id == question.card.id }
            model.restore(question.card)
            withAnimation(SwipeMotion.advance) {
                returnOffset = .zero
                returnAngle = 0
            }
        }
    }

    /// Le « ? », en haut à droite de la vue.
    ///
    /// Il est le seul élément permanent du bandeau — le compteur et l'annulation
    /// vont et viennent, lui reste, et c'est ce qui en fait un repère plutôt qu'un
    /// bouton qu'on cherche. Posé le dernier de la rangée, il ne bouge donc
    /// jamais : « Annuler » apparaît à sa gauche.
    ///
    /// Les trois directions ne sont pas devinables et l'écran n'a aucune autre
    /// place où les écrire — une légende permanente sous le deck a déjà été
    /// essayée, et retirée pour ça.
    private var helpButton: some View {
        Button {
            Haptics.impact(.light, intensity: 0.6)
            presentGuide()
        } label: {
            SwipeHelpGlyph()
                .foregroundStyle(showGuide ? Ink.ink : Ink.ink2)
                // La cible déborde le tracé : 17 pt ne se touchent pas.
                .frame(width: 44, height: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.9))
        .accessibilityLabel(String(localized: "Revoir comment ça marche", bundle: .app))
        // Le tracé n'occupe pas toute sa grille : il laisse 4 pt de vide à sa
        // droite. Sans ce retrait, le « ? » s'alignerait sur son cadre et non sur
        // son encre, et rentrerait de 4 pt par rapport à tout le reste de l'écran.
        .padding(.trailing, -4)
    }

    // MARK: - Le deck

    private var deckArea: some View {
        GeometryReader { proxy in
            let card = cardSize(in: proxy.size)

            ZStack {
                if model.cards.isEmpty {
                    placeholderState
                        .padding(.horizontal, 32)
                } else {
                    cardStack(size: card)
                }

                ForEach(departing) { item in
                    DepartingCardView(item: item, size: card, genre: genre(for: item.card)) {
                        departing.removeAll { $0.id == item.id }
                    }
                }

                answerColumn(card: card)
            }
            // La carte doit tenir entière sur l'écran : son texte s'arrête au
            // premier cran des tailles d'accessibilité. Posé sur toute la pile,
            // pour qu'une carte qui s'envole garde la taille de texte qu'elle
            // avait sous le doigt.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { deckFrame = $0 }
            // Le toast est posé sur le haut du **deck**, et non sur le haut de
            // l'écran : le bandeau au-dessus porte l'annulation, et la masquer
            // pendant la seconde et demie qui suit un classement serait la
            // masquer précisément au moment où on s'en sert. Ici il ne recouvre
            // que le haut de l'affiche.
            // Il s'efface devant les réponses : « J'ai adoré » est à cette
            // hauteur, et le toast parle du film d'avant.
            .overlay(alignment: .top) {
                toastLayer
                    .opacity(showsAnswers ? 0 : 1)
                    .animation(.easeOut(duration: 0.12), value: showsAnswers)
            }
        }
    }

    /// Taille de carte calculée à partir de la place réellement disponible.
    ///
    /// Explicite, et non déduite d'un `aspectRatio` qui se propagerait à
    /// travers la pile de vues : c'est ce qui garantit que la carte ne peut
    /// pas déborder, quelle que soit la taille proposée par le parent.
    private func cardSize(in available: CGSize) -> CGSize {
        let usableWidth = available.width - Self.deckHorizontalInset * 2
        // Les cartes du dessous débordent vers le bas, il leur faut leur place.
        let usableHeight = available.height - Self.deckVerticalInset * 2 - Self.backingCardsOverhang
        // L'affiche à ses proportions, puis la légende sous elle.
        let plate = min(plateReserve, SwipeCardView.plateHeight * 1.35)
        let width = max(0, min(usableWidth, (usableHeight - plate) / Self.posterRatio))
        return CGSize(width: width, height: width * Self.posterRatio + plate)
    }

    /// Les trois réponses, posées sur la carte et immobiles pendant que
    /// celle-ci s'en va. Rien n'entre en scène : elles paraissent sur place dès
    /// que le geste est engagé à droite, et s'effacent au lâcher.
    @ViewBuilder
    private func answerColumn(card: CGSize) -> some View {
        if let layout = answerLayout {
            SwipeAnswerColumn(
                lit: litAnswer,
                rowWidth: layout.rowWidth,
                rowHeight: layout.rowHeight,
                spacing: layout.spacing
            )
            .position(x: layout.centerX, y: layout.centerY)
            .frame(width: card.width, height: card.height)
            .opacity(showsAnswers ? 1 : 0)
            .animation(.easeOut(duration: showsAnswers ? 0.1 : 0.16), value: showsAnswers)
        }
    }

    private func cardStack(size: CGSize) -> some View {
        // Les deux cartes qu'on voit dépasser sous celle du dessus.
        let backing = Array(model.cards.dropFirst().prefix(2))

        return ZStack {
            ForEach(Array(backing.enumerated()).reversed(), id: \.element.id) { index, card in
                let step = depth(at: index)

                SwipeCardView(
                    card: card,
                    genre: genre(for: card),
                    posterWaitsFor: model.cards.first?.posterURL
                )
                .frame(width: size.width, height: size.height)
                .scaleEffect(1 - Self.deckScaleStep * step)
                .offset(y: Self.deckStep * step)
                .opacity(Self.deckOpacity(atDepth: step))
                .allowsHitTesting(false)
                // Seule la carte du dessus se lit : les deux dessous
                // répétaient titre et consigne.
                .accessibilityHidden(true)
                .transition(.opacity)
            }

            if let card = model.cards.first {
                let pivot = SwipeMotion.pivot(for: drag, grabbedHigh: grabbedHigh)

                SwipeCardView(
                    card: card,
                    genre: genre(for: card),
                    verdict: currentVerdict?.verdict,
                    verdictIntensity: currentVerdict?.intensity ?? 0,
                    isArmed: gesture?.isArmed ?? false,
                    isSynopsisOpen: isSynopsisOpen,
                    showsCompass: (isPressing || showsReminder) && !isSynopsisOpen,
                    onPlateHeight: { height in
                        // Le synopsis ouvert fait grandir la plaque, et le
                        // geste le referme : c'est la plaque repliée qui compte.
                        if plate?.cardID != card.id || height < plate?.height ?? 0 {
                            plate = PlateMeasure(cardID: card.id, height: height)
                        }
                    },
                    onTap: toggleSynopsis,
                    onDoubleTap: love,
                    trailer: trailer,
                    onTrailer: { openTrailer(of: card) },
                    onReadMore: { readingCard = card }
                )
                .frame(width: size.width, height: size.height)
                .overlay {
                    if showsLoveHint {
                        SwipeLoveHint(isSeries: card.isSeries)
                            .padding(.horizontal, 16)
                            .offset(y: -size.height * 0.06)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                            .task {
                                try? await Task.sleep(for: .seconds(5))
                                withAnimation(.easeOut(duration: 0.2)) { showsLoveHint = false }
                            }
                    }
                }
                .offset(x: drag.width + returnOffset.width, y: drag.height + returnOffset.height)
                .rotationEffect(.degrees(pivot.angle + returnAngle), anchor: pivot.anchor)
                // Le geste n'existe pas pour VoiceOver ni Switch Control : les
                // cinq réponses y sont des actions, sans quoi le deck ne se
                // tranchait pas du tout.
                .accessibilityAction(named: Text(SwipeDirection.left.title)) { accessibleCommit(.left) }
                .accessibilityAction(named: Text(SwipeDirection.up.title)) { accessibleCommit(.up) }
                .accessibilityAction(named: Text(SwipeAnswer.seen.title)) { accessibleCommit(.right) }
                .accessibilityAction(named: Text(SwipeAnswer.loved.title)) { accessibleCommit(.right, answer: .loved) }
                .accessibilityAction(named: Text(SwipeAnswer.disliked.title)) { accessibleCommit(.right, answer: .disliked) }
                // Les boutons de la plaque, que l'élément combiné avale. Le
                // résumé ouvert se lit déjà en entier : « Voir plus » n'y est pas.
                .accessibilityAction(named: Text("Voir la bande-annonce", bundle: .app)) { openTrailer(of: card) }
                .accessibilityFocused($isCardFocused)
                .gesture(dragGesture(card: size))
                // Le geste de décision ne part qu'au bout de huit points : il ne
                // sait donc rien du moment où le doigt se pose, qui est
                // justement celui où l'on hésite. Ce second geste, à distance
                // nulle et simultané, ne sert qu'à cet instant-là et ne décide
                // de rien.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            guard !isPressing else { return }
                            withAnimation(SwipeMotion.unfold) { isPressing = true }
                        }
                        .onEnded { _ in releasePress() }
                )
                .id(card.id)
                .transition(.identity)
            }
        }
        // Le seul mouvement que le deck a encore à jouer de lui-même : un flick
        // court valide sans que la pile ait eu le temps d'arriver, et c'est ce
        // ressort qui rattrape le cran manquant. Un glissement mené jusqu'au
        // seuil, lui, ne déclenche rien ici — la pile y est déjà.
        //
        // Le dépliage du synopsis, lui, est animé **dans** la carte et non ici :
        // refermer le synopsis se fait à la première image d'un glissement, et
        // un ressort posé à cette hauteur ferait traîner la carte derrière le
        // doigt pendant toute sa détente.
        .animation(SwipeMotion.advance, value: model.cards.first?.id)
    }

    /// La profondeur d'une carte du dessous, en crans, **avancement du geste
    /// déduit**.
    ///
    /// C'est la pièce maîtresse de la fluidité du deck : chaque carte occupe la
    /// place de celle qui la précède à mesure que la carte du dessus s'en va. Au
    /// moment du lâcher, il n'y a donc plus un cran à franchir — la carte
    /// suivante est déjà exactement là où la carte du dessus va la remplacer, à
    /// la même échelle et à la même opacité, et le raccord est invisible.
    /// L'écran sautait d'un cran après coup, en 0,32 s, une fois la décision
    /// prise.
    private func depth(at index: Int) -> CGFloat {
        max(0, CGFloat(index + 1) - dragProgress)
    }

    /// La première carte du dessous est pleinement opaque — elle est le prochain
    /// film, pas un décor. Celles d'après s'éteignent, sans jamais disparaître :
    /// c'est ce qui donne au deck une épaisseur lisible.
    private static func deckOpacity(atDepth depth: CGFloat) -> Double {
        guard depth > 1 else { return 1 }
        return max(0.55, 1 - 0.3 * Double(depth - 1))
    }

    private var placeholderState: some View {
        Group {
            if let errorMessage = model.errorMessage {
                PlanEmptyState(
                    icon: .salle,
                    title: format == .series
                        ? String(localized: "Impossible de charger les séries", bundle: .app)
                        : String(localized: "Impossible de charger les films", bundle: .app),
                    message: errorMessage,
                    actionTitle: String(localized: "Réessayer", bundle: .app),
                    action: { Task { await model.retry() } }
                )
            } else if model.isLoading {
                VStack(spacing: 16) {
                    CinechillSpinner(size: 34)
                    Text("On prépare ta sélection…", bundle: .app)
                        .planFont(12.5)
                        .foregroundStyle(Ink.ink3)
                }
            } else if model.isExhausted {
                PlanEmptyState(
                    icon: .hall,
                    title: format == .series
                        ? String(localized: "Plus de séries pour l'instant", bundle: .app)
                        : String(localized: "Plus de films pour l'instant", bundle: .app),
                    message: format == .series
                        ? String(localized: "Les séries que tu as passées reviendront plus tard.", bundle: .app)
                        : String(localized: "Les films que tu as passés reviendront plus tard.", bundle: .app),
                    actionTitle: String(localized: "Voir ma galerie", bundle: .app),
                    action: { selectedTab = 3 },
                    secondaryTitle: String(localized: "Chercher encore", bundle: .app),
                    secondaryAction: { Task { await model.restart() } }
                )
            } else {
                // Un lot vide isolé ne déclare pas l'épuisement : sans relance,
                // l'écran restait noir pour de bon.
                CinechillSpinner(size: 34)
                    .task { await model.start() }
            }
        }
    }

    // MARK: - L'aide aux gestes

    @ViewBuilder
    private var guideOverlay: some View {
        if showGuide, popupQueue.current == .guide {
            SwipeGuideOverlay(onClose: closeGuide)
                // La séquence tourne tant que la planche est là ; son retrait
                // annule la `task` qui la fait tourner.
                .transition(.opacity)
                .zIndex(20)
        }
    }

    /// L'accusé de réception. Il ne recouvre que le haut de l'affiche : la légende
    /// de la carte suivante — son titre, son année, sa note — est ce qu'on lit
    /// pour trancher, et elle vit dans la plaque du bas.
    @ViewBuilder
    private var toastLayer: some View {
        if let mark = toast {
            PlanToast(
                title: mark.title,
                destination: mark.destination,
                isAcquired: mark.isAcquired
            ) {
                if toast?.id == mark.id { toast = nil }
            }
            .id(mark.id)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var milestoneOverlay: some View {
        if popupQueue.current == .sessionMilestone, let milestone = model.celebratedMilestone {
            ZStack {
                Ink.ground.opacity(0.55)
                    .ignoresSafeArea()
                SwipeMilestoneOverlay(count: milestone, isSeries: format == .series)
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92)))
            .allowsHitTesting(false)
            .task(id: milestone) {
                Haptics.success()
                AccessibilityNotification.Announcement(
                    SwipeMilestoneOverlay.spokenText(count: milestone, isSeries: format == .series)
                ).post()
                try? await Task.sleep(for: .milliseconds(1900))
                withAnimation(.easeOut(duration: 0.3)) {
                    model.celebratedMilestone = nil
                }
            }
        }
    }

    /// Les films vus sont la seule étape qui reste.
    private var opensDoor: Bool {
        doorProgress(doorStore.door(for: format)).remaining.allSatisfy { $0.key == .memoire }
    }

    @ViewBuilder
    private var goalMilestoneOverlay: some View {
        if popupQueue.current == .goal, let milestone = goalMilestone, let target = memoryArtifact?.target {
            ZStack {
                Ink.ground.opacity(0.55)
                    .ignoresSafeArea()
                SwipeGoalMilestoneOverlay(count: milestone, target: target, isSeries: format == .series, opensDoor: opensDoor)
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
            .allowsHitTesting(false)
            .task(id: milestone) {
                Haptics.success()
                AccessibilityNotification.Announcement(
                    SwipeGoalMilestoneOverlay.spokenText(count: milestone, target: target, isSeries: format == .series, opensDoor: opensDoor)
                ).post()
                // Plus long que le palier de session : il y a une phrase à lire.
                try? await Task.sleep(for: .milliseconds(2600))
                withAnimation(.easeOut(duration: 0.25)) {
                    goalMilestone = nil
                }
                popupQueue.finish(.goal)
            }
        }
    }

    // MARK: - Geste

    /// Avancement du geste en cours vers son seuil, entre 0 et 1.
    private var dragProgress: CGFloat {
        currentVerdict.map { CGFloat($0.intensity) } ?? 0
    }

    private var currentVerdict: (verdict: SwipeVerdict, intensity: Double)? {
        guard let engaged = gesture?.engaged else { return nil }
        let verdict: SwipeVerdict = switch engaged.direction {
        case .left: .skipped
        case .up: .watchlist
        case .right: .seen
        }
        return (verdict, Double(engaged.progress))
    }

    private func dragGesture(card: CGSize) -> some Gesture {
        // L'espace de l'écran : la place qui reste au doigt se mesure jusqu'à
        // ses bords, et la carte, elle, bouge.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                // La carte est seule propriétaire de la courbe de son dépliage :
                // ici on n'a qu'à refermer, et sous condition — une écriture
                // d'état par image de geste invaliderait la vue pour rien.
                if isSynopsisOpen { isSynopsisOpen = false }

                var tracker: SwipeGestureTracker
                if let gesture, gestureStart == value.startLocation {
                    tracker = gesture
                } else {
                    tracker = SwipeGestureTracker(room: Self.room(around: value.startLocation))
                    gestureStart = value.startLocation
                    litAnswer = nil
                    // Relevé une seule fois par geste : le point d'appui d'une
                    // carte ne change pas en cours de route.
                    grabbedHigh = touchHeight(of: value.startLocation, in: card) < card.height / 2
                }

                let wasLocked = tracker.isLocked
                tracker.update(to: value.translation, at: Self.now)
                if tracker.isLocked, !wasLocked {
                    answerLayout = SwipeAnswerLayout(
                        card: card,
                        plateHeight: plate?.height ?? card.height * 0.3,
                        touchY: touchHeight(of: value.startLocation, in: card) + tracker.lockHeight
                    )
                    if showsLoveHint { showsLoveHint = false }
                }
                adopt(tracker)

                let side = value.translation.width > 0 ? tracker.rightReach : SwipeGestureTracker.sideDistance
                drag = CGSize(
                    width: SwipeMotion.resisted(value.translation.width, threshold: side),
                    height: SwipeMotion.resisted(
                        value.translation.height * tracker.verticalFollow,
                        threshold: SwipeGestureTracker.upDistance
                    )
                )
            }
            .onEnded { value in
                releasePress()
                let outcome = gesture?.release(
                    at: value.translation,
                    predicted: value.predictedEndTranslation,
                    time: Self.now
                )
                let velocity = CGSize(
                    width: value.predictedEndTranslation.width - value.translation.width,
                    height: value.predictedEndTranslation.height - value.translation.height
                )
                switch outcome {
                case .left:
                    commit(.left, velocity: velocity)
                case .up:
                    commit(.up, velocity: velocity)
                case .right(let answer):
                    // La hauteur a servi à choisir : la carte part à droite,
                    // pas en diagonale.
                    commit(.right, answer: answer, velocity: CGSize(width: velocity.width, height: velocity.height * 0.2))
                case nil:
                    endGesture()
                    withAnimation(recenterMotion) { drag = .zero }
                }
            }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// La place autour du doigt. Huit et dix points de garde : sur les tout
    /// derniers, la dalle perd le contact.
    private static func room(around point: CGPoint) -> SwipeGestureTracker.Room {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }
            .first ?? CGSize(width: 393, height: 852)
        return SwipeGestureTracker.Room(
            right: screen.width - 8 - point.x,
            up: point.y - 10,
            down: screen.height - 10 - point.y
        )
    }

    /// La hauteur du doigt dans la carte au repos, depuis son bord haut.
    private func touchHeight(of point: CGPoint, in card: CGSize) -> CGFloat {
        point.y - deckFrame.midY + card.height / 2
    }

    /// Prend le nouvel état du geste, et le fait sentir : un cran au seuil, un
    /// autre, plus léger, quand on repasse dessous, et un à chaque réponse qui
    /// s'allume. C'est ce qui rend la limite négociable au doigt, sans jamais
    /// l'écrire.
    private func adopt(_ tracker: SwipeGestureTracker) {
        let wasArmed = gesture?.isArmed ?? false
        let previousAnswer = gesture?.litAnswer
        gesture = tracker

        if tracker.isArmed != wasArmed {
            if tracker.isArmed {
                Haptics.impact(.light, intensity: 0.85)
            } else {
                Haptics.selection()
            }
        } else if tracker.litAnswer != previousAnswer {
            Haptics.selection()
        }

        if showsAnswers != tracker.isLocked { showsAnswers = tracker.isLocked }
        if tracker.isLocked, litAnswer != tracker.litAnswer { litAnswer = tracker.litAnswer }

        // Un doigt immobile n'envoie plus rien : on revient voir de nous-mêmes
        // s'il s'est posé sur une réponse.
        guard tracker.needsSettling, settleTask == nil else { return }
        settleTask = Task {
            while gesture?.needsSettling == true {
                try? await Task.sleep(for: .milliseconds(30))
                // Annulée, elle ne touche plus à rien : un autre geste a pu
                // commencer, avec sa propre relecture.
                guard !Task.isCancelled else { return }
                guard var current = gesture, current.needsSettling else { break }
                current.settle(at: Self.now)
                if current != gesture { adopt(current) }
            }
            settleTask = nil
        }
    }

    /// Le geste est fini, tranché ou abandonné. La réponse reste allumée le
    /// temps que la colonne s'efface : c'est la dernière chose qu'on a lue.
    private func endGesture() {
        settleTask?.cancel()
        settleTask = nil
        gesture = nil
        showsAnswers = false
    }

    /// Un geste coupé par iOS ne range rien : la carte revient au centre et la
    /// colonne s'efface. Le court délai laisse passer `onEnded`, qui a déjà
    /// tout rangé quand le doigt s'est levé normalement.
    private func recoverInterruptedGesture() {
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !isDragging, gesture != nil else { return }
            endGesture()
            releasePress()
            withAnimation(recenterMotion) { drag = .zero }
        }
    }

    /// Le rappel au centre garde son petit dépassement, sauf quand le
    /// mouvement est réduit : la carte revient alors sans rebond.
    private var recenterMotion: Animation {
        reduceMotion ? .smooth(duration: 0.2) : SwipeMotion.recenter
    }

    /// Une décision prise sans geste (VoiceOver, Switch Control), annoncée
    /// puisque rien ne se voit partir.
    private func accessibleCommit(_ direction: SwipeDirection, answer: SwipeAnswer = .seen) {
        guard let card = model.topCard else { return }
        commit(direction, answer: answer, velocity: answer == .loved ? CGSize(width: 240, height: 0) : .zero)
        // « Il » ne reprend pas une série : on l'accorde.
        let outcome = direction.confirmation(answer: answer, isSeries: card.isSeries)
            ?? (card.isSeries
                ? String(localized: "Elle reviendra plus tard", bundle: .app)
                : String(localized: "Il reviendra plus tard", bundle: .app))
        // Une série vue pose d'abord sa question : rien n'est encore rangé.
        if !(card.isSeries && direction == .right) {
            AccessibilityNotification.Announcement("\(card.title). \(outcome)").post()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            isCardFocused = true
        }
    }

    /// Le film et son avis partent ensemble : une seule décision, que
    /// « Revenir » défait d'un coup.
    private func commit(_ direction: SwipeDirection, answer: SwipeAnswer = .seen, velocity: CGSize) {
        guard let card = model.topCard else { return }

        Haptics.impact(.medium)
        let pivot = SwipeMotion.pivot(for: drag, grabbedHigh: grabbedHigh)
        departing.append(
            DepartingCard(
                card: card,
                direction: direction,
                // La carte reprend son vol exactement où le doigt l'a laissée —
                // position comprimée par la résistance comprise, sinon elle
                // sauterait en avant à l'instant du lâcher.
                start: drag,
                velocity: velocity,
                angle: pivot.angle,
                anchor: pivot.anchor,
                loved: answer == .loved,
                reduceMotion: reduceMotion
            )
        )
        lastCommitted = direction
        drag = .zero
        endGesture()
        isSynopsisOpen = false
        // Une série vue pose d'abord sa question : rien n'est rangé avant.
        if card.isSeries, case .right = direction {
            toast = nil
            if showsLoveHint { showsLoveHint = false }
            updateLoveHint(after: answer)
            askWhere(card, answer: answer)
            return
        }
        model.sessionMilestonesEnabled = memoryIsDone
        model.swipe(direction, answer: answer)
        if case .right = direction {
            checkGoalMilestone()
            updateLoveHint(after: answer)
        } else if showsLoveHint {
            withAnimation(.easeOut(duration: 0.15)) { showsLoveHint = false }
        }

        // La feuille de saga passe avant le toast : quand elle s'ouvre, c'est
        // elle qui accuse réception, et un toast qui descend pendant qu'elle
        // monte ferait deux accusés pour un geste.
        offerSagaIfAny(for: card, direction: direction, answer: answer)
        // Une feuille « dans la même veine » arrivée pendant un geste attend
        // le geste suivant, entre deux cartes.
        presentPendingSheetIfIdle()
        offerLoveGridIfDue(after: direction, answer: answer, card: card)

        // Après `swipe`, parce que c'est lui qui sait si un palier vient d'être
        // franchi : la célébration plein écran dit déjà que le film est rangé, et
        // deux accusés de réception pour le même geste en font un de trop.
        if let confirmation = direction.confirmation(answer: answer, isSeries: card.isSeries), !popupQueue.isBusy {
            let note = hallNote(for: card, direction: direction)
            toast = ToastMark(
                title: note?.title ?? card.title,
                destination: note?.text ?? confirmation,
                isAcquired: direction.verdict.isFilled
            )
        }
    }

    /// « Denis Villeneuve, encore 2 films avant son entrée dans ton hall of
    /// fame », ou son compte s'il y est déjà. Rien pour le film qui le fait
    /// entrer : l'écran de l'entrée le dira.
    private func hallNote(for card: SwipeCard, direction: SwipeDirection) -> (title: String, text: String)? {
        guard case .right = direction, !card.isSeries else { return nil }
        let hall = HallOfFameStore.shared
        let library = libraryStore.galleryIDs
        let after = library.union([card.mediaItem.id])
        if let entry = hall.entry(for: card.mediaItem) {
            let now = ArtistProgress(entry.titles, in: after)
            guard now.seen > ArtistProgress(entry.titles, in: library).seen else { return nil }
            return (card.title, String(localized: "\(now.text) pour \(entry.artist.name)", bundle: .app))
        }
        guard !library.contains(card.mediaItem.id),
              let (artist, progress) = hall.nearest(for: card.mediaItem, in: after) else { return nil }
        return (artist.name, progress.entryText)
    }

    /// La saga, proposée **après un « vu » seulement**.
    ///
    /// C'est la condition qui rend la feuille légitime : la personne vient de
    /// déclarer qu'elle connaît ce film, donc la question « et les autres ? » a
    /// un sens et peut rapporter sept films pour un tap. Après un film passé,
    /// elle n'en aurait aucun — et le serveur met déjà la suite de la saga en
    /// retrait de lui-même. Ni après un « Pas aimé » : on ne propose pas les
    /// suites d'un film à qui vient de dire qu'il ne l'a pas aimé.
    ///
    /// Une série ne passe pas ici : « Tu en es où ? » demande ses saisons.
    private func offerSagaIfAny(for card: SwipeCard, direction: SwipeDirection, answer: SwipeAnswer) {
        guard case .right = direction, answer != .disliked else { return }
        // Un palier occupe déjà l'écran : deux planches l'une sur l'autre ne
        // se lisent pas, et la saga passe son tour.
        guard card.hasSagaToOffer, let collectionID = card.collectionID else { return }
        let offer = SagaOffer(source: .collection(collectionID), originID: card.mediaItem.id, title: card.title)
        guard !offeredSagas.contains(offer.id) else { return }
        let owned = Set(libraryStore.galleryItems.map(\.id))
        Task {
            guard let ready = await offer.prepared(excluding: owned) else { return }
            // Le temps du chargement, une autre fenêtre a pu prendre l'écran,
            // ou la personne a quitté Découvrir : la saga passe alors son tour
            // (elle ne vaut qu'à l'instant). Elle n'est comptée comme proposée
            // qu'une fois réellement montrée.
            guard isDiscoverFront, sagaOffer == nil, popupQueue.request(.saga) else { return }
            offeredSagas.insert(ready.id)
            toast = nil
            sagaOffer = ready
        }
    }

    /// Le reste de la saga des films cochés dans une mosaïque.
    ///
    /// La feuille ne s'ouvrait qu'après un « vu » dans le deck : Harry Potter
    /// ou Star Wars, cochés dans une mosaïque où ils passent souvent les
    /// premiers, ne la déclenchaient jamais, et la mosaïque suivante écarte
    /// les sagas déjà en galerie. Deux feuilles au plus, la saga qui a le plus
    /// de films à cocher d'abord : au-delà, le deck reprendra la suite.
    private func offerSagasAfterGrid(_ ticked: [SwipeCard]) {
        var seenCollections = Set<Int>()
        let offers = ticked.compactMap { card -> SagaOffer? in
            guard !card.isSeries, let collection = card.collectionID,
                  seenCollections.insert(collection).inserted else { return nil }
            let offer = SagaOffer(source: .collection(collection), originID: card.mediaItem.id, title: card.title)
            return offeredSagas.contains(offer.id) ? nil : offer
        }
        guard !offers.isEmpty else { return }
        Task {
            // Les films cochés partent au serveur avec la mosaïque ; la galerie
            // du téléphone les reçoit un instant plus tard. Le temps aussi que
            // la mosaïque se referme et que le guichet respire.
            try? await Task.sleep(for: .milliseconds(900))
            let owned = Set(libraryStore.galleryItems.map(\.id)).union(ticked.map(\.mediaItem.id))
            var ready: [SagaOffer] = []
            for offer in offers {
                if let prepared = await offer.prepared(excluding: owned) { ready.append(prepared) }
            }
            let remaining: (SagaOffer) -> Int = { offer in
                (offer.preloaded?.parts ?? []).filter { !owned.contains($0.libraryID) }.count
            }
            queuedSagaOffers += ready.sorted { remaining($0) > remaining($1) }.prefix(2)
            presentNextQueuedSaga()
        }
    }

    /// La suivante des feuilles de saga d'une mosaïque, une fois la
    /// précédente refermée.
    ///
    /// Une mosaïque fait grossir la galerie d'un coup : une étape de la Porte
    /// ou un badge s'annonce souvent juste après. La feuille attend alors que
    /// l'écran se libère, une demi-minute au plus, au lieu de se perdre comme
    /// celle d'un simple balayage.
    private func presentNextQueuedSaga(attempt: Int = 0) {
        guard sagaOffer == nil, !queuedSagaOffers.isEmpty else { return }
        // Ailleurs que sur Découvrir (autre onglet, profil ouvert), la feuille
        // ne pourrait pas se présenter : elle attend comme si l'écran était pris.
        guard !popupQueue.isBusy, isDiscoverFront else {
            guard attempt < 50 else {
                queuedSagaOffers = []
                return
            }
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                presentNextQueuedSaga(attempt: attempt + 1)
            }
            return
        }
        let next = queuedSagaOffers.removeFirst()
        guard !offeredSagas.contains(next.id), popupQueue.request(.saga) else {
            presentNextQueuedSaga(attempt: attempt + 1)
            return
        }
        offeredSagas.insert(next.id)
        toast = nil
        sagaOffer = next
    }

    /// Une planche de goût, seulement quand elle compte pour ouvrir CinéMatch.
    ///
    /// Le rythme : les quatre étapes de la Porte s'allument ensemble à cent
    /// films. À N films, chaque étape de goût devrait en être à N %. Son retard
    /// est l'écart entre cette part attendue et la part faite. La planche posée
    /// est celle de l'étape la plus en retard, si le retard est réel (2 cœurs,
    /// ou 4 films à revoir). Une étape faite, ou à l'heure, n'est jamais
    /// demandée.
    ///
    /// Au plus une planche toutes les vingt cartes, après un « vu », pour ne
    /// pas freiner le balayage qui remplit la galerie. Toutes les dix dès
    /// quatre-vingt-cinq films, pour que le goût ne retarde pas l'ouverture.
    /// Des coups de cœur restés vides deux pages de suite attendent quarante
    /// cartes ; les déceptions avancent même vides et ne sont pas espacées.
    /// Toujours par le guichet : jamais sur un geste qui vient d'ouvrir une
    /// autre fenêtre.
    ///
    /// Les avis donnés dans le geste comptent dès le lâcher, avant d'être
    /// revenus du serveur : qui dit ce qu'il pense en balayant n'a pas à le
    /// redire dans une planche.
    private func offerLoveGridIfDue(after direction: SwipeDirection, answer: SwipeAnswer, card: SwipeCard) {
        cardsSinceLoveGrid += 1
        // Une carte qui ouvre sa saga lui laisse la place : la feuille de saga
        // arrive après le réseau, et la planche, demandée tout de suite,
        // l'aurait écartée alors qu'elle passe avant elle. Un « Pas aimé »
        // n'ouvre pas de saga.
        guard case .right = direction, format == .film, !card.isSeries, loveGrid == nil,
              answer == .disliked || !card.hasSagaToOffer, isDiscoverFront else { return }

        let door = doorStore.door(for: .film)
        let films = libraryStore.galleryFilms
        let pace = min(1, Double(films.count) / Double(max(1, door.artifact(.memoire)?.target ?? 50)))
        let judged = model.judgedIDs
        let open = films.filter { !$0.isLoved && $0.dislikedAt == nil && !judged.contains($0.id) }.count
        guard open >= Self.loveGridMinimumEntries else { return }

        // Une page de déceptions fait avancer l'étape même vide : rien ne
        // l'espace. Une page de coups de cœur vide n'apporte rien : deux de
        // suite, la question attend quarante cartes, même près du but.
        func spacing(_ kind: TasteGridKind) -> Int {
            if kind == .loved, TasteGridSheet.emptyPages(kind) >= 2 { return 40 }
            // Près du but, la question revient plus vite : 85 % de la Porte,
            // quel que soit le nombre de films qu'elle demande.
            return pace >= 0.85 ? 10 : 20
        }
        /// Le retard d'une étape de goût, ou `nil` si elle n'est pas à poser.
        func lag(_ kind: TasteGridKind) -> Double? {
            let key: DoorArtifactKey = kind == .loved ? .coeur : .deceptions
            let minimumGallery = kind == .loved ? Self.loveGridMinimumGallery : Self.deceptionGridMinimumGallery
            guard let artifact = door.artifact(key), !artifact.done, artifact.target > 0,
                  films.count >= minimumGallery, cardsSinceLoveGrid >= spacing(kind) else { return nil }
            let value = pace - Double(tasteCount(artifact)) / Double(artifact.target)
            let minimum = kind == .loved ? Self.lovedMinimumLag : Self.dislikedMinimumLag
            return value >= minimum ? value : nil
        }

        let kind: TasteGridKind
        switch (lag(.loved), lag(.disliked)) {
        case let (loved?, disliked?): kind = loved >= disliked ? .loved : .disliked
        case (.some, nil): kind = .loved
        case (nil, .some): kind = .disliked
        case (nil, nil): return
        }
        guard popupQueue.request(.loveGrid) else { return }
        cardsSinceLoveGrid = 0
        loveGrid = kind
    }

    /// Où en est une étape de la Porte, avis du deck compris : ceux qui sont en
    /// main ou partis, et que la galerie n'a pas encore rendus.
    private func tasteCount(_ artifact: DoorArtifact) -> Int {
        let waiting = model.pendingSeen.filter { $0.card.isSeries == (format == .series) }
        switch artifact.artifactKey {
        case .coeur:
            let confirmed = format == .series ? libraryStore.lovedSeasonCount : libraryStore.lovedCount
            return max(artifact.current, confirmed + waiting.filter(\.loved).count)
        case .deceptions:
            return artifact.current + waiting.filter(\.disliked).count
        case .memoire, .eventail, nil:
            return artifact.current
        }
    }

    /// La planche des coups de cœur à présenter, tenue tant qu'autre chose
    /// occupe l'écran.
    private var loveGridBinding: Binding<TasteGridKind?> {
        Binding(
            get: { popupQueue.current == .loveGrid ? loveGrid : nil },
            set: { if $0 == nil { loveGrid = nil } }
        )
    }

    /// La mosaïque à présenter, tenue tant qu'autre chose occupe l'écran.
    /// Celle de départ en plein écran, la relance en feuille.
    private func gridBinding(_ kind: ProbeGridKind) -> Binding<ProbeGridKind?> {
        Binding(
            get: {
                let turn: PopupQueue.Kind = kind == .start ? .startGrid : .relanceGrid
                guard model.gridRequest == kind, popupQueue.current == turn else { return nil }
                return kind
            },
            set: { if $0 == nil { model.gridRequest = nil } }
        )
    }

    /// La feuille des autres films du réalisateur, ou des films proches.
    ///
    /// Elle arrive du serveur une seconde après le « vu » qui l'a demandée :
    /// le doigt peut déjà être sur la carte suivante. Elle ne s'ouvre donc
    /// qu'entre deux gestes, et se perd si une autre feuille ou un palier
    /// occupe déjà l'écran : elle n'est qu'un raccourci.
    private func presentPendingSheetIfIdle() {
        guard let pending = model.pendingSheet, drag == .zero, !isPressing else { return }
        model.pendingSheet = nil
        let offer = SagaOffer(
            source: .picks(pending.offer),
            originID: pending.originID,
            title: pending.originTitle
        )
        guard !offeredSagas.contains(offer.id), isDiscoverFront, sagaOffer == nil,
              popupQueue.request(.saga) else { return }
        offeredSagas.insert(offer.id)
        toast = nil
        sagaOffer = offer
    }

    /// Découvrir est à l'écran, sans rien présenté par-dessus hors guichet :
    /// une feuille du deck peut s'y présenter.
    private var isDiscoverFront: Bool {
        selectedTab == 2 && !showProfile && readingCard == nil && playingTrailer == nil
            && !showDoorSteps && doorGrid == nil && pendingQuestion == nil
    }

    /// Le retour arrière. La carte rentre par le bord d'où elle est sortie : sans
    /// ça, annuler fait apparaître un film au centre de l'écran, et rien ne dit
    /// que c'est celui qu'on vient d'écarter.
    private func undo() {
        Haptics.impact(.light)
        // Le film n'est plus rangé : sa confirmation ne doit pas rester à
        // l'écran une seconde de plus.
        toast = nil

        guard let direction = lastCommitted, !reduceMotion else {
            withAnimation(SwipeMotion.advance) { undoDecision() }
            departing.removeAll { $0.card.id == model.topCard?.id }
            return
        }

        returnOffset = Self.returnOrigin(for: direction)
        returnAngle = Self.returnAngle(for: direction)
        undoDecision()
        // La carte encore en vol disparaît : sinon on en voyait deux, l'une
        // qui finissait de sortir pendant que l'autre rentrait.
        departing.removeAll { $0.card.id == model.topCard?.id }

        Task { @MainActor in
            // Une frame de battement, sinon SwiftUI regroupe l'insertion de la
            // carte et la remise à zéro dans la même passe : la carte serait
            // rendue directement en place, et ne reviendrait de nulle part.
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(SwipeMotion.advance) {
                returnOffset = .zero
                returnAngle = 0
            }
        }
    }

    /// Le film revient sans son avis. Un coup de cœur annulé ne compte pas
    /// non plus dans ceux qui retirent le rappel du double tap.
    private func undoDecision() {
        if model.undo()?.loved == true { lovesInDeck = max(0, lovesInDeck - 1) }
    }

    private static func returnOrigin(for direction: SwipeDirection) -> CGSize {
        switch direction {
        case .right: CGSize(width: 520, height: 40)
        case .left: CGSize(width: -520, height: 40)
        case .up: CGSize(width: 0, height: -640)
        }
    }

    private static func returnAngle(for direction: SwipeDirection) -> Double {
        switch direction {
        case .right: 7
        case .left: -7
        case .up: 0
        }
    }

    /// Le coup de cœur : deux taps sur l'affiche valent « vu et adoré ».
    ///
    /// C'est le raccourci de « J'ai adoré », qu'on peut aussi choisir dans le
    /// geste. Le double tap est celui que tout le monde connaît pour « j'aime ».
    ///
    /// La carte part à droite, comme un « vu » : le cœur s'ajoute à la
    /// destination, il ne la remplace pas. Elle marque d'abord un temps sur
    /// place, le cœur posé dessus — voir `DepartingCardView`.
    private func love() {
        guard drag == .zero, model.topCard != nil else { return }
        // La carte part sous le doigt : le geste de contact, lié à son
        // identité, ne recevrait jamais sa fin, et la boussole resterait
        // allumée sur la suivante.
        releasePress()
        // Avec VoiceOver, rien ne se voit partir : la décision s'annonce et le
        // focus revient sur la carte suivante, comme pour les autres réponses.
        if voiceOverEnabled {
            accessibleCommit(.right, answer: .loved)
        } else {
            commit(.right, answer: .loved, velocity: CGSize(width: 240, height: 0))
        }
    }

    // MARK: - Le rappel du coup de cœur

    /// Après un « vu » : le rappel part si l'on range des films à la file sans
    /// en adorer un, et s'efface au geste suivant, quel qu'il soit.
    ///
    /// Un coup de cœur compte, d'où qu'il vienne. Un « Pas aimé » ne compte ni
    /// pour ni contre : c'est un avis donné, pas un cœur oublié.
    private func updateLoveHint(after answer: SwipeAnswer) {
        if showsLoveHint {
            withAnimation(.easeOut(duration: 0.15)) { showsLoveHint = false }
        }
        guard answer != .disliked else { return }
        guard answer != .loved else {
            seenWithoutLove = 0
            lovesInDeck += 1
            return
        }
        seenWithoutLove += 1
        let today = Date.now.formatted(.iso8601.year().month().day())
        guard seenWithoutLove >= Self.loveHintStreak,
              lovesInDeck < Self.loveHintRetiredAfter,
              loveHintDay != today,
              guideSeen
        else { return }
        seenWithoutLove = 0
        loveHintDay = today
        // La carte suivante finit d'arriver avant que le rappel s'y pose.
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            // La planche des coups de cœur vient de s'ouvrir sur le même
            // geste : le rappel ne se pose pas sous elle.
            guard model.topCard != nil, !popupQueue.isBusy else { return }
            withAnimation(.easeOut(duration: 0.22)) { showsLoveHint = true }
        }
    }

    // MARK: - Le palier de la galerie

    private var memoryArtifact: DoorArtifact? {
        doorStore.door(for: format).artifact(.memoire)
    }

    private var memoryIsDone: Bool { memoryArtifact?.done == true }

    /// Ce que la Porte compte, d'après la bibliothèque locale : des films, ou
    /// des séries distinctes. La carte encore en main compte déjà.
    private var localMemoryCount: Int {
        // La carte en main, et les « vu » partis mais pas encore revenus.
        let pending = model.pendingSeen.map(\.card)
        if format == .series {
            var ids = Set(libraryStore.gallerySeasons.map(\.tmdbId))
            for card in pending where card.isSeries { ids.insert(card.tmdbId) }
            return ids.count
        }
        var ids = Set(libraryStore.galleryFilms.map(\.tmdbId))
        for card in pending where !card.isSeries { ids.insert(card.tmdbId) }
        return ids.count
    }

    /// Le palier franchi par ce « vu », s'il y en a un, une fois par palier et
    /// par format dans la vie du compte : annuler puis reranger ne le refête pas.
    ///
    /// Le compte vient de la galerie, carte en main comprise. Il partait de la
    /// galerie du premier film de la session plus les balayages suivants : les
    /// films cochés dans une mosaïque ou une feuille de saga n'y entraient
    /// jamais, et la planche annonçait 25 films à qui en avait 34.
    private func checkGoalMilestone() {
        guard !memoryIsDone, libraryStore.hasLoadedGalleryOnce,
              let target = memoryArtifact?.target, target > 0 else { return }
        let count = localMemoryCount
        let storageKey = Self.goalMilestonesKey(format)
        var celebrated = Set(UserDefaults.standard.array(forKey: storageKey) as? [Int] ?? [])
        guard let step = SwipeGoalMilestoneOverlay.steps(for: target).last(where: { $0 <= count }),
              count - step < 3, !celebrated.contains(step)
        else { return }
        celebrated.insert(step)
        UserDefaults.standard.set(Array(celebrated).sorted(), forKey: storageKey)
        // Le vrai nombre, pas le palier : à 27, la planche dit 27.
        goalMilestone = count
        popupQueue.request(.goal)
    }

    private func toggleSynopsis() {
        guard model.topCard?.overview?.isEmpty == false else { return }
        Haptics.impact(.light, intensity: 0.6)
        isSynopsisOpen.toggle()
    }

    // MARK: - La bande-annonce

    /// Cherche la clé de la vidéo, puis la joue par-dessus l'écran.
    private func openTrailer(of card: SwipeCard) {
        guard trailer == .idle || trailer == .failed else { return }
        Haptics.impact(.light, intensity: 0.6)
        trailer = .loading
        trailerTask = Task {
            do {
                let key = card.isSeries
                    ? try await TVClient().series(id: card.tmdbId).trailerKey
                    : try await BackendDetailClient().itemDetails(id: card.tmdbId, mediaType: .movie).trailerKey
                guard !Task.isCancelled, model.topCard?.id == card.id else { return }
                guard let key, !key.isEmpty else {
                    trailer = .missing
                    announceTrailer(String(localized: "Pas de bande-annonce", bundle: .app))
                    return
                }
                trailer = .idle
                // Parti pendant la recherche, on ne lance pas une vidéo sur
                // un écran qu'il a quitté.
                guard isDiscoverFront, !popupQueue.isBusy else { return }
                withAnimation(.easeOut(duration: 0.2)) { playingTrailer = key }
            } catch {
                guard !Task.isCancelled, model.topCard?.id == card.id else { return }
                trailer = .failed
                announceTrailer(String(localized: "La bande-annonce n'a pas pu se charger.", bundle: .app))
            }
        }
    }

    /// Le bouton change de mots sous les yeux ; VoiceOver doit l'entendre.
    private func announceTrailer(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    private func resetTrailer() {
        trailerTask?.cancel()
        trailerTask = nil
        trailer = .idle
    }

    private func genre(for card: SwipeCard) -> String? {
        card.genreIds.lazy.compactMap { catalog.name(forGenre: $0) }.first
    }

    // MARK: - L'aide

    /// Ouvre l'aide à la toute première venue sur l'onglet.
    ///
    /// Le drapeau est posé **avant** l'animation, et non à la fermeture : quitter
    /// l'écran en cours de route ne doit pas condamner l'utilisateur à revoir la
    /// planche à chaque retour. Le « ? » est là pour ceux qui l'ont manquée.
    ///
    /// La courte attente laisse la bascule d'onglet se terminer — une planche qui
    /// arrive dans le même mouvement que l'écran se lit comme un raté d'animation.
    ///
    /// L'onboarding montre déjà les gestes : il marque la planche comme vue en
    /// se fermant (`OnboardingTour.finish`), et elle ne s'ouvre alors plus
    /// d'elle-même. Elle sert aux comptes qui n'ont pas eu d'onboarding, et à
    /// ceux qui ont appris les gestes d'avant (voir `SwipeGuideOverlay.seenKey`).
    private func openGuideOnFirstVisit() async {
        guard !guideSeen else { return }
        try? await Task.sleep(for: .milliseconds(280))
        guard !guideSeen, selectedTab == 2 else { return }
        guideSeen = true
        presentGuide()
    }

    /// Le doigt se lève : la boussole s'efface, quelle que soit l'issue du
    /// geste. Elle est appelée aussi bien par le relâchement simple que par la
    /// fin d'un glissement, parce que ni l'un ni l'autre ne couvre les deux cas.
    private func releasePress() {
        guard isPressing else { return }
        withAnimation(SwipeMotion.unfold) { isPressing = false }
    }

    /// Le rappel des trois issues : cinq secondes à l'arrivée, puis il s'efface.
    ///
    /// La planche des gestes ne s'ouvre qu'une fois dans une vie, et
    /// l'onboarding non plus. Ce rappel-ci revient à chaque
    /// visite parce qu'il ne coûte rien : il ne demande aucun geste, ne
    /// recouvre pas la carte et part tout seul. Il tient la même place que la
    /// boussole du contact, si bien qu'on ne lit jamais deux dispositifs pour
    /// la même chose.
    ///
    /// Il se tait derrière la planche, qui dit déjà les gestes, et il laisse
    /// la bascule d'onglet se terminer :
    /// un rappel qui arrive dans le même mouvement que l'écran se lit comme un
    /// raté d'animation.
    private func playReminder() async {
        try? await Task.sleep(for: .milliseconds(420))
        guard !showGuide, selectedTab == 2 else { return }

        // Sans carte de tête, la boussole n'a aucun support : mieux vaut ne
        // rien jouer que consommer le rappel à vide.
        guard !model.cards.isEmpty else { return }

        withAnimation(SwipeMotion.unfold) { showsReminder = true }
        try? await Task.sleep(for: .seconds(5))
        guard !Task.isCancelled else { return }
        withAnimation(SwipeMotion.unfold) { showsReminder = false }
    }

    private func closeGuide() {
        guard showGuide else { return }
        withAnimation(.easeOut(duration: 0.22)) { showGuide = false }
        popupQueue.finish(.guide)
    }

    /// La planche des gestes passe par le guichet comme les autres : appelée
    /// pendant qu'une fenêtre est ouverte, elle attend son tour.
    private func presentGuide() {
        guard popupQueue.request(.guide) else { return }
        withAnimation(.easeOut(duration: 0.2)) { showGuide = true }
    }

    /// Ce qui est déjà rangé, dans l'identité des cartes. Une série compte dès
    /// qu'une de ses saisons est rangée : le deck demande si on la connaît, et
    /// cette question a déjà sa réponse.
    private var libraryIDs: Set<String> {
        Set(libraryStore.galleryItems.map { "\($0.mediaType.rawValue)-\($0.tmdbId)" })
            .union(libraryStore.watchlistItems.map { "\($0.mediaType.rawValue)-\($0.tmdbId)" })
    }
}

/// La plaque de légende d'une carte, mesurée synopsis fermé.
private struct PlateMeasure: Equatable {
    let cardID: String
    let height: CGFloat
}

// MARK: - La confirmation à l'écran

/// Un toast en cours d'affichage. L'identité est portée par un `UUID` et non par
/// le film : classer deux fois le même titre — après une annulation — doit bien
/// rejouer la confirmation.
private struct ToastMark: Identifiable {
    let id = UUID()
    let title: String
    let destination: String
    let isAcquired: Bool
}

// MARK: - Carte en cours de sortie

/// Une carte déjà tranchée, qui finit son vol pendant que le deck a déjà
/// avancé — c'est ce qui permet d'enchaîner les swipes sans attendre la fin de
/// l'animation précédente.
private struct DepartingCard: Identifiable {
    let id = UUID()
    let card: SwipeCard
    let direction: SwipeDirection
    let start: CGSize
    /// La course restante projetée au moment du lâcher. C'est elle qui donne au
    /// vol sa direction : une carte lancée en diagonale part en diagonale.
    let velocity: CGSize
    let angle: Double
    let anchor: UnitPoint
    /// Un coup de cœur : la carte s'arrête le temps que le cœur s'y pose.
    let loved: Bool
    let reduceMotion: Bool
}

private struct DepartingCardView: View {
    let item: DepartingCard
    let size: CGSize
    let genre: String?
    let onFinished: () -> Void

    @State private var offset: CGSize
    @State private var angle: Double
    @State private var opacity: Double = 1
    @State private var showsLove = false

    init(item: DepartingCard, size: CGSize, genre: String?, onFinished: @escaping () -> Void) {
        self.item = item
        self.size = size
        self.genre = genre
        self.onFinished = onFinished
        _offset = State(initialValue: item.start)
        _angle = State(initialValue: item.angle)
    }

    var body: some View {
        SwipeCardView(
            card: item.card,
            genre: genre,
            verdict: item.direction.verdict,
            verdictIntensity: 1,
            isArmed: true
        )
        .frame(width: size.width, height: size.height)
        .overlay { SwipeLoveBurst(isOn: showsLove) }
        .offset(offset)
        .rotationEffect(.degrees(angle), anchor: item.anchor)
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            if item.loved {
                // Le cœur se voit avant que la carte parte : sans ce temps, il
                // s'envolerait avec elle sans avoir été lu.
                withAnimation(item.reduceMotion ? .easeOut(duration: 0.15) : SwipeLoveBurst.pop) {
                    showsLove = true
                }
                // Dans le geste, on vient de choisir « J'ai adoré » et de lancer
                // la carte : l'arrêt est plus court qu'au double tap.
                let pause = item.reduceMotion ? 450 : (item.start == .zero ? 520 : 320)
                try? await Task.sleep(for: .milliseconds(pause))
            }
            guard !item.reduceMotion else {
                withAnimation(.easeOut(duration: 0.2)) { opacity = 0 }
                try? await Task.sleep(for: .milliseconds(220))
                onFinished()
                return
            }

            withAnimation(SwipeMotion.flight) {
                offset = exitOffset
                // La carte continue de tourner en s'en allant : c'est ce qui la
                // fait lire comme lancée, et non comme tirée par un rail.
                angle = item.angle + spin
            }
            // La carte quitte le cadre avant de s'effacer. L'écran la faisait
            // fondre sur toute sa course, ce qui la faisait disparaître au milieu
            // de l'écran plutôt que sortir par un bord.
            withAnimation(.easeOut(duration: 0.12).delay(0.18)) { opacity = 0 }

            try? await Task.sleep(for: .milliseconds(340))
            onFinished()
        }
    }

    private var spin: Double {
        switch item.direction {
        case .right: 5
        case .left: -5
        case .up: item.start.width > 0 ? 3 : -3
        }
    }

    /// Le point de sortie, dans le sens du geste. La course perpendiculaire est
    /// reprise du lancer, bornée : un flick très oblique ne doit pas envoyer la
    /// carte à l'autre bout de la diagonale.
    private var exitOffset: CGSize {
        let travel: CGFloat = 680
        switch item.direction {
        case .right:
            return CGSize(width: travel, height: item.start.height + drift(item.velocity.height))
        case .left:
            return CGSize(width: -travel, height: item.start.height + drift(item.velocity.height))
        case .up:
            return CGSize(width: item.start.width + drift(item.velocity.width), height: -(size.height + 420))
        }
    }

    private func drift(_ velocity: CGFloat) -> CGFloat {
        min(220, max(-220, velocity * 0.5))
    }
}
