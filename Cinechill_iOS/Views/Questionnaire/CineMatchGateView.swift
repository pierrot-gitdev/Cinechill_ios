//
//  CineMatchGateView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La porte de CinéMatch — l'écran verrouillé aux trois artéfacts.
///
/// Une porte monumentale garde l'onglet tant que le profil n'est pas prêt. Son
/// montant central est une serrure sertie de trois médaillons ; chacun est lié
/// à une condition mesurée par le serveur, s'allume quand elle est remplie, et
/// un conduit de lumière monte de médaillon en médaillon comme une jauge à
/// trois crans. Le dernier posé, la clé de voûte — le C de la Salle —
/// s'embrase et la porte s'ouvre.
///
/// **La cérémonie entière ne se joue qu'une fois par format** ; ensuite, à
/// chaque lancement, les battants s'ouvrent en version courte. Elle rend la
/// main d'elle-même : les battants finissent leur course et l'entrée
/// de séance prend la place. Pas de bouton pour confirmer — on ne demande pas
/// à quelqu'un de valider qu'il veut franchir une porte qu'il vient de voir
/// s'ouvrir.
///
/// **La DA rompt ici avec « Le Plan », volontairement.** La porte reprend la
/// grammaire des badges du profil : montures d'or biseautées, champs émaillés,
/// halos, état éteint dérivé en désaturant comme un badge verrouillé. C'est la
/// seule zone colorée de l'écran — le chrome autour (en-tête, boutons,
/// typographie) reste strictement « Le Plan », et les teintes des artéfacts
/// sont des couleurs de données qui ne sortent jamais de la porte.
///
/// Le texte est réduit : un sur-titre, la jauge, la prochaine étape et sa
/// mesure, le CTA qui y mène. Le détail des autres se découvre en touchant les
/// artéfacts.
///
/// Ce que cet écran ne fait **pas** : annoncer un artéfact gagné. Un artéfact
/// se gagne ailleurs — un balayage dans Découvrir, un cœur posé depuis la
/// galerie — et l'annonce doit tomber là où l'on est, pas à la prochaine
/// visite. Elle vit donc à la racine (`DoorCelebrationOverlay`), pilotée par
/// `DoorStore` ; ici on ne fait que peindre l'état et ouvrir les battants.
struct CineMatchGateView: View {
    let door: DoorState
    /// La porte affichée vient-elle du serveur ? Tant que non — cache local ou
    /// état initial — rien ne se fête et rien ne se consomme : seule une
    /// mesure réelle a le droit d'écrire l'histoire des célébrations.
    let isMeasured: Bool
    /// Les cœurs déjà posés, montrés en direct dans la feuille du Cœur : le
    /// serveur recompte à la prochaine ouverture, mais l'écran n'attend pas.
    let lovedCount: Int
    let onProfileTap: () -> Void
    /// Vers Découvrir — là où la galerie se remplit.
    let onDiscover: () -> Void
    /// Vers la planche des coups de cœur.
    let onLovePicker: () -> Void
    /// La planche « Lesquels n'as-tu pas aimés ? ».
    let onDeceptionGrid: () -> Void
    /// Les battants sont grands ouverts : la place est à l'entrée de séance.
    /// Appelé par la cérémonie elle-même — on ne demande pas à quelqu'un de
    /// confirmer qu'il veut franchir une porte qu'il vient de voir s'ouvrir.
    let onEnter: () -> Void
    /// Une célébration d'artéfact occupe l'écran : la porte attend son tour
    /// plutôt que de jouer son ouverture derrière une planche.
    var isCelebrating = false
    /// La Porte des films ou celle des séries : chacune a droit à sa cérémonie
    /// entière, une fois.
    var format: MediaFormat = .film

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Les onglets restent montés quand on les quitte : sans lui, la Porte
    /// gagnée depuis Découvrir s'ouvrait dans l'onglet caché, et sa
    /// cérémonie, qui ne se joue en entier qu'une fois, était perdue.
    @Environment(\.isSelectedTab) private var isSelectedTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var detailArtifact: DoorArtifactKey?
    /// L'action demandée depuis la feuille, jouée à sa fermeture complète :
    /// ouvrir une feuille — ou changer d'onglet — pendant qu'une autre s'anime
    /// en sortie échoue silencieusement de temps en temps sur iOS.
    @State private var pendingDetailAction: DoorArtifactKey?
    /// 0 = fermée, 1 = grande ouverte. C'est la seule valeur animée de l'écran.
    @State private var openProgress: Double = 0
    /// Les battants sont en mouvement : l'écran ne répond plus, et le bas se
    /// tait. On ne franchit un seuil qu'une fois, autant le regarder.
    @State private var isOpening = false
    @State private var hasPlayedOpening = false
    /// Une séquence est en route, du premier battant à `onEnter`. Elle reste
    /// vraie si la tâche est annulée avant la fin : c'est à quoi la tâche
    /// suivante reconnaît une ouverture interrompue.
    @State private var openingInFlight = false
    /// Le numéro de la séquence en cours. Une tâche annulée ne touche plus à
    /// l'état si une autre a pris le relais entre-temps.
    @State private var openingRun = 0
    /// Un toucher pendant la cérémonie la saute, la première fois comme dans sa
    /// version courte.
    @State private var openingSkipped = false
    /// Le travelling avant, une fois les battants écartés : la scène grandit
    /// et le seuil passe hors champ, comme si on entrait dans le salon.
    @State private var zoom: Double = 1
    /// Mesurés pour que le travelling finisse **dans** l'accueil (`DoorEntry`).
    /// Tous en coordonnées globales, et figés pendant l'ouverture : la scène
    /// agrandie fausserait sa propre mesure.
    @State private var sceneFrame: CGRect = .zero
    @State private var roomFrame: CGRect = .zero
    /// Ce qui reste sous l'accueil, derrière la barre d'onglets : le salon doit
    /// le remplir aussi à la fin du travelling.
    @State private var roomBottomInset: CGFloat = 0
    @State private var headerBottom: CGFloat = SalonGeometry.typicalChromeBottom
    /// La hauteur du bloc de texte du bas, mesurée. Elle grandit avec la taille
    /// du texte (Dynamic Type) : la scène se réduit d'autant au lieu de passer
    /// sous le texte, et le voile la suit.
    @State private var contentHeight: CGFloat = 205

    var body: some View {
        ZStack(alignment: .bottom) {
            PlanGround(tone: .cineMatch).ignoresSafeArea()

            doorLayer
            // Le voile ne sert qu'au texte du bas, qui se tait à l'ouverture :
            // il s'efface avec les battants pour ne pas assombrir le canapé.
            veil.opacity(1 - openProgress)
            // Porte gagnée, il n'y a plus rien à dire : la cérémonie parle, et
            // le seuil se franchit de lui-même.
            if !door.unlocked { content }
        }
        .overlay(alignment: .top) {
            // L'interrupteur fait partie de l'en-tête : le bas mesuré est le
            // sien, comme dans l'accueil, pour que le travelling y finisse.
            VStack(alignment: .leading, spacing: 0) {
                AppHeaderView(
                    title: String(localized: "CinéMatch", bundle: .app),
                    onProfileTap: onProfileTap,
                    groundTone: .cineMatch
                )
                FormatSwitch(isEnabled: !isOpening)
                    .padding(.horizontal, Metrics.margin)
                    // Détaché du filet de l'en-tête, comme dans Découvrir.
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                    .opacity(1 - openProgress)
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.frame(in: .global).maxY
            } action: { bottom in
                headerBottom = bottom
            }
        }
        // Le cadre de l'accueil : même parent que la porte, mais le salon monte
        // sous la barre d'état. Un lecteur qui ignore la zone sûre du haut en
        // reprend exactement l'emprise.
        .background {
            GeometryReader { _ in
                Color.clear
                    .onGeometryChange(for: CGRect.self) { geometry in
                        geometry.frame(in: .global)
                    } action: { frame in
                        guard !isOpening else { return }
                        roomFrame = frame
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
                        guard !isOpening else { return }
                        roomBottomInset = inset
                    }
            }
            .ignoresSafeArea(edges: .top)
        }
        .sheet(
            item: $detailArtifact,
            onDismiss: {
                guard let key = pendingDetailAction else { return }
                pendingDetailAction = nil
                switch key {
                case .coeur: onLovePicker()
                case .deceptions: onDeceptionGrid()
                default: onDiscover()
                }
            }
        ) { key in
            DoorArtifactSheet(
                artifactKey: key,
                door: door,
                lovedCount: lovedCount,
                onAction: {
                    pendingDetailAction = key
                    detailArtifact = nil
                }
            )
            // Passé les tailles d'accessibilité, la fiche ne tient plus dans
            // une demi-hauteur.
            .presentationDetents(
                dynamicTypeSize.isAccessibilitySize ? [.medium, .large] : [.medium]
            )
            .presentationDragIndicator(.visible)
        }
        // Rien ne répond pendant que les battants tournent : c'est la seule
        // fois où l'écran prend la main sur l'utilisateur, et il la rend.
        .allowsHitTesting(!isOpening)
        // Posé après le verrou : rien d'autre ne répond pendant l'ouverture,
        // sauf ce toucher qui la passe.
        .overlay {
            if isOpening {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: skipOpening)
                    .accessibilityElement()
                    .accessibilityLabel(String(localized: "Passer l'ouverture", bundle: .app))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, skipOpening)
            }
        }
        .task(id: openingTrigger) { await playOpeningIfNeeded() }
    }

    // MARK: - L'ouverture

    /// La course des battants. Assez lente pour qu'on la regarde : c'est le
    /// seul moment de cérémonie de l'application, et on ne la voit en entier
    /// qu'une fois.
    private static let openingDuration: Double = 3
    /// La version courte, aux lancements suivants. Rejouer quatre secondes et
    /// demie tous les soirs ferait d'une fête une attente : on garde le geste
    /// (les battants qui cèdent, le pas en avant) sous la seconde.
    private static let shortOpeningDuration: Double = 0.55
    private static let shortEntryDuration: Double = 0.4

    /// Le format dont on a déjà vu la cérémonie entière, sur cet appareil.
    private var openingPlayedKey: String { "cinematch.doorOpeningPlayed.\(format.rawValue)" }
    /// Le temps que la porte close, gagnée, se laisse regarder avant de céder.
    private static let openingLeadIn: Double = 0.3
    /// Le travelling avant. En accélération : on hésite, puis on entre.
    private static let entryDuration: Double = 1.2
    /// L'agrandissement au terme du travelling tant que la scène n'est pas
    /// mesurée. Mesurée, c'est `DoorEntry` qui le fixe : juste assez pour que
    /// le salon peint recouvre l'accueil, et que le chambranle sorte du cadre.
    private static let entryZoom: Double = 3.6

    /// Ce qui peut relancer la séquence : la porte qui se gagne, ou la planche
    /// de célébration qui se retire.
    private var openingTrigger: String {
        "\(door.unlocked)-\(isCelebrating)-\(isSelectedTab)"
    }

    /// Le raccord avec l'accueil, dès que la scène et l'accueil sont mesurés.
    private var entry: DoorEntry? {
        DoorEntry(
            sceneFrame: sceneFrame, roomFrame: roomFrame,
            bottomInset: roomBottomInset, headerBottom: headerBottom
        )
    }

    /// Les battants s'écartent, puis le seuil se propose.
    ///
    /// L'animation ne se joue qu'une fois par montage : revenir sur l'onglet
    /// après coup retrouve la porte déjà ouverte, sans rejouer la cérémonie.
    private func playOpeningIfNeeded() async {
        guard door.unlocked else {
            // La Porte n'est pas encore ouverte, ou celle d'un autre compte
            // l'était. Une fois ouverte, elle ne se referme plus.
            openProgress = 0
            zoom = 1
            isOpening = false
            openingInFlight = false
            hasPlayedOpening = false
            openingSkipped = false
            return
        }
        // Une séquence annulée en route : on repart de la porte close. Selon
        // l'ordre des réveils, l'ancienne tâche ne l'a pas encore défaite.
        if openingInFlight { resetOpening() }
        guard !isCelebrating, !hasPlayedOpening, isSelectedTab else { return }
        hasPlayedOpening = true
        openingInFlight = true
        openingRun += 1
        let run = openingRun

        guard !reduceMotion else {
            openProgress = 1
            // Pas de travelling : c'est précisément le mouvement de caméra
            // que « Réduire les animations » demande d'éviter.
            zoom = 1
            // Même sans mouvement, la porte ouverte se laisse voir un instant :
            // basculer dans la même image donnerait l'impression d'un écran
            // sauté plutôt que d'un seuil franchi.
            try? await Task.sleep(for: .milliseconds(700))
            guard shouldContinueOpening(run) else { return }
            openingInFlight = false
            onEnter()
            return
        }

        isOpening = true
        if UserDefaults.standard.bool(forKey: openingPlayedKey) {
            await playShortOpening(run)
            return
        }
        // Vue, même sautée : on a assisté au moment où la porte cède.
        UserDefaults.standard.set(true, forKey: openingPlayedKey)
        // Un temps avant : la porte close, gagnée, se laisse regarder. Sans
        // lui l'ouverture démarre dans le même souffle que l'annonce qui la
        // précède, et les deux se mangent.
        try? await Task.sleep(for: .seconds(Self.openingLeadIn))
        guard shouldContinueOpening(run) else { return }
        Haptics.success()
        withAnimation(.easeInOut(duration: Self.openingDuration)) { openProgress = 1 }
        try? await Task.sleep(for: .seconds(Self.openingDuration))
        guard shouldContinueOpening(run) else { return }

        // On entre dans la foulée, sans temps mort : les battants finissent
        // leur course et le pas est déjà engagé. L'accélération fait tout le
        // travail — un travelling linéaire se lit comme un zoom d'image, une
        // entrée commence lentement et finit vite.
        withAnimation(.easeIn(duration: Self.entryDuration)) {
            zoom = entry.map { Double($0.zoom) } ?? Self.entryZoom
        }
        try? await Task.sleep(for: .seconds(Self.entryDuration))
        guard shouldContinueOpening(run) else { return }
        isOpening = false
        openingInFlight = false
        onEnter()
    }

    /// Les battants cèdent d'un trait et l'on entre aussitôt : pas de temps
    /// d'arrêt ni d'haptique, ce n'est plus une nouvelle.
    private func playShortOpening(_ run: Int) async {
        withAnimation(.easeOut(duration: Self.shortOpeningDuration)) { openProgress = 1 }
        try? await Task.sleep(for: .seconds(Self.shortOpeningDuration))
        guard shouldContinueOpening(run) else { return }
        withAnimation(.easeIn(duration: Self.shortEntryDuration)) {
            zoom = entry.map { Double($0.zoom) } ?? Self.entryZoom
        }
        try? await Task.sleep(for: .seconds(Self.shortEntryDuration))
        guard shouldContinueOpening(run) else { return }
        isOpening = false
        openingInFlight = false
        onEnter()
    }

    /// La séquence peut-elle continuer ?
    ///
    /// La tâche s'annule dès que `openingTrigger` change en route : l'onglet
    /// quitté, ou une célébration d'artéfact rendue par `doorStore.refresh()`
    /// pendant que les battants tournent. Elle rendait alors la main sans rien
    /// défaire : `isOpening` restait vrai, l'écran ne répondait plus qu'au
    /// toucher qui passe l'ouverture, le travelling restait figé sur le salon
    /// peint, et `hasPlayedOpening` empêchait de la rejouer. L'écran avait
    /// l'air gelé.
    ///
    /// Une séquence annulée remet donc la porte close et la cérémonie à jouer :
    /// la tâche suivante la reprend (en version courte) quand l'onglet revient
    /// ou que la célébration se retire.
    private func shouldContinueOpening(_ run: Int) -> Bool {
        if openingSkipped || run != openingRun { return false }
        guard Task.isCancelled else { return true }
        resetOpening()
        return false
    }

    /// La porte close, la cérémonie à rejouer, sans animation.
    private func resetOpening() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            openProgress = 0
            zoom = 1
        }
        isOpening = false
        openingInFlight = false
        hasPlayedOpening = false
    }

    /// Saute à la fin : battants ouverts, et l'on entre. L'entrée dans
    /// l'accueil garde son fondu, si bien que rien ne saute à l'œil.
    private func skipOpening() {
        guard isOpening, !openingSkipped else { return }
        openingSkipped = true
        openingInFlight = false
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            openProgress = 1
            zoom = 1
        }
        isOpening = false
        onEnter()
    }

    // MARK: - La porte

    /// Le point fixe du travelling tant que la scène n'est pas mesurée : un peu
    /// au-dessus du centre, à hauteur de la télé. Mesurée, la scène calcule le
    /// sien (`DoorEntry.anchor`), celui qui pose le salon peint sur l'accueil.
    private static let vanishingPoint = UnitPoint(x: 0.5, y: 0.384)

    private var doorLayer: some View {
        VStack(spacing: 0) {
            DoorSceneView(
                door: door,
                isOpen: door.unlocked,
                openProgress: openProgress,
                entry: entry,
                onArtifactTap: { key in
                    Haptics.impact(.light, intensity: 0.7)
                    detailArtifact = key
                }
            )
            .aspectRatio(390 / 404, contentMode: .fit)
            // `scaleEffect` ne change pas la mise en page : la scène déborde
            // du cadre en grandissant, ce qui est exactement l'effet cherché.
            .scaleEffect(zoom, anchor: entry?.anchor ?? Self.vanishingPoint)
            // Mesurée **par-dessus** l'agrandissement, dont elle est la
            // référence. Posée en dessous, la mesure globale lisait la scène
            // agrandie : dès `isOpening` repassé à faux, pendant le fondu
            // vers l'accueil, elle trouvait un cadre 3,6 fois plus grand,
            // `DoorEntry` tombait à `nil`, le point fixe sautait et le salon
            // peint laissait place à un aplat. Au-dessus du `scaleEffect`, le
            // cadre est celui de la mise en page, que le zoom ne touche pas.
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .global)
            } action: { frame in
                guard !isOpening else { return }
                sceneFrame = frame
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 104)

            Spacer(minLength: 0)
        }
        // La scène s'arrête au-dessus du bloc de texte. Sur les grands écrans
        // elle est limitée par la largeur et rien ne bouge ; sur un iPhone SE
        // ou avec un texte agrandi, elle se réduit plutôt que d'être recouverte.
        // Elle peut mordre de vingt points sur le voile, pas sur le texte : agrandi,
        // il monte jusque-là.
        .padding(.bottom, max(0, contentHeight + (dynamicTypeSize.isAccessibilitySize ? 8 : -20)))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Le voile de lisibilité du bas — le rôle documenté de `PlanScrim`.
    private var veil: some View {
        LinearGradient(
            stops: [
                .init(color: CineMatchInk.ground.opacity(0), location: 0),
                .init(color: CineMatchInk.ground.opacity(0.6), location: 0.35),
                .init(color: CineMatchInk.ground.opacity(0.96), location: 0.66),
                .init(color: CineMatchInk.ground, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        // 380 pour le bloc de 205 pt d'origine ; il suit le bloc s'il grandit.
        .frame(height: contentHeight + 175)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Le contenu

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if door.series {
                    Text("Pour débloquer CinéMatch des séries", bundle: .app)
                } else {
                    Text("Pour débloquer CinéMatch", bundle: .app)
                }
            }
            .planLabel()
            .foregroundStyle(Ink.ink2)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(door.litCount)")
                    .planTitle(26)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink)
                // Deux clés distinctes plutôt qu'un ternaire dans `Text` : un
                // ternaire produit une `String` et sortirait du catalogue.
                Group {
                    // En français, zéro prend le singulier.
                    if door.litCount <= 1 {
                        Text("étape sur \(door.stepCount)", bundle: .app)
                    } else {
                        Text("étapes sur \(door.stepCount)", bundle: .app)
                    }
                }
                .planLabel()
                .foregroundStyle(Ink.ink2)
            }
            .padding(.top, 8)
            // Le chiffre et son unité se lisent d'un trait : « 3 étapes sur 4 ».
            .accessibilityElement(children: .combine)

            gauge
                .padding(.top, 8)

            nextStepBlock
                .padding(.top, 16)

            PlanButton(title: primaryTitle, action: primaryAction)
                .padding(.top, 20)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, Metrics.margin)
        .wideColumn(Wide.actions + 2 * Metrics.margin)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .opacity(isOpening ? 0 : 1)
        .animation(Metrics.shift, value: door.litCount)
        .animation(.easeOut(duration: 0.35), value: isOpening)
        .accessibilityElement(children: .contain)
    }

    // MARK: - La prochaine étape

    /// La première étape qui manque, dans l'ordre de la porte. Toutes se
    /// commencent tout de suite : aucune n'attend les autres.
    private var nextStep: DoorArtifactKey? {
        door.keys.first { door.artifact($0)?.done != true }
    }

    /// Ce qu'il reste à faire, nommé, avec sa mesure. « Termine les
    /// étapes. » disait la même chose à 0 et à 3 sur 4 : on ne savait ni
    /// laquelle manquait ni où aller sans toucher chaque médaillon.
    @ViewBuilder
    private var nextStepBlock: some View {
        if let nextStep {
            let step = door.artifact(nextStep)
            // Le Cœur se lit dans la bibliothèque locale, plus fraîche que la
            // dernière mesure du serveur : la feuille fait le même choix.
            let current = nextStep == .coeur
                ? max(lovedCount, step?.current ?? 0)
                : step?.current ?? 0
            let target = step?.target ?? 0

            VStack(alignment: .leading, spacing: 8) {
                Text("Prochaine étape : \(nextStep.displayName(series: door.series))", bundle: .app)
                    .planTitle(22)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(nextStep.condition(in: door))
                        .planFont(13.5)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if target > 0 {
                        Text(String(localized: "\(min(current, target)) sur \(target)", bundle: .app))
                            .planFont(13.5)
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink2)
                            .layoutPriority(1)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Termine les \(door.stepCount) étapes.", bundle: .app)
                .planTitle(22)
                .foregroundStyle(Ink.ink)
        }
    }

    /// Le bouton mène à la prochaine étape, pas toujours à Découvrir : un
    /// « Compléter ma galerie » affiché à qui n'a plus que des coups de cœur à
    /// poser l'envoyait au mauvais endroit.
    private var primaryTitle: String {
        switch nextStep {
        case .coeur?, .deceptions?:
            return nextStep?.actionTitle ?? ""
        case .memoire?, .eventail?, nil:
            return door.series
                ? String(localized: "Découvrir des séries", bundle: .app)
                : String(localized: "Compléter ma galerie", bundle: .app)
        }
    }

    private func primaryAction() {
        switch nextStep {
        case .coeur?: onLovePicker()
        case .deceptions?: onDeceptionGrid()
        case .memoire?, .eventail?, nil: onDiscover()
        }
    }

    /// La jauge à trois crans, dans les trois teintes : le seul endroit du bas
    /// d'écran où la couleur des artéfacts descend, cran par cran. Chaque
    /// cellule suit **son** artéfact, pas un compte : rien n'impose que la
    /// porte s'allume dans l'ordre.
    private var gauge: some View {
        HStack(spacing: 6) {
            ForEach(door.keys, id: \.self) { key in
                Rectangle()
                    .fill(
                        door.artifact(key)?.done == true
                            ? Color(hex: key.hue)
                            : Ink.rule
                    )
                    .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - La scène

/// La porte elle-même : chambranle de bronze riveté, fronton en gradins,
/// vantaux émaillés à filets d'or, poignées et gonds, et le montant-serrure aux
/// trois médaillons. Tout le trait est dessiné dans un repère de 390 × 404
/// puis mis à l'échelle de la largeur disponible.
private struct DoorSceneView: View {
    let door: DoorState
    let isOpen: Bool
    /// 0 = fermée, 1 = grande ouverte sur le salon.
    let openProgress: Double
    /// Le salon à peindre derrière les battants.
    let entry: DoorEntry?
    let onArtifactTap: (DoorArtifactKey) -> Void

    /// Le repère de conception, hérité des maquettes.
    private static let design = CGSize(width: 390, height: 404)

    /// Centre vertical et rayon de monture de chaque médaillon, de bas en haut,
    /// dans l'ordre de `DoorArtifactKey`.
    ///
    /// Quatre places pour la Porte des films : un pas régulier de 73 à 75
    /// points, des montures de 21 points, la Mémoire la plus large, en socle.
    /// Entre deux montures, le conduit garde 26 points de lumière à chaque
    /// étage : la jauge se lit à pas égaux.
    ///
    /// Trois pour la Porte des séries, qui n'a pas « Tes déceptions » : le
    /// Cœur se pose sous la couronne, l'Éventail au milieu, des montures de
    /// 22 points et 65 points de conduit par étage.
    private static func seats(for door: DoorState) -> [(key: DoorArtifactKey, y: CGFloat, r: CGFloat)] {
        if door.keys.count >= 4 {
            return [(.memoire, 320, 24), (.eventail, 245, 21), (.coeur, 172, 21), (.deceptions, 99, 21)]
        }
        return [(.memoire, 320, 24), (.eventail, 209, 22), (.coeur, 100, 22)]
    }

    /// Les segments du conduit, de bas en haut : un par artéfact, du bas du
    /// montant ou de la monture d'en dessous jusqu'à la sienne, puis la
    /// couronne vers la clé de voûte.
    fileprivate static func conduits(for door: DoorState) -> [(y: CGFloat, h: CGFloat)] {
        if door.keys.count >= 4 {
            return [(346, 26), (268, 26), (195, 26), (122, 26), (46, 30)]
        }
        return [(346, 26), (231, 65), (122, 65), (46, 30)]
    }

    var body: some View {
        GeometryReader { proxy in
            let s = proxy.size.width / Self.design.width

            ZStack(alignment: .topLeading) {
                DoorCanvas(door: door, isOpen: isOpen, entry: entry, openProgress: openProgress)

                // Les médaillons s'effacent avant que les vantaux ne bougent :
                // la serrure n'a plus de raison d'être une fois la porte
                // gagnée, et les laisser voler avec les battants ferait lire
                // la scène comme un décor qui se démonte.
                ForEach(Array(Self.seats(for: door).enumerated()), id: \.element.key) { index, seat in
                    medallion(seat, index: index, scale: s)
                }
                .opacity(1 - min(1, openProgress * 2.5))
                .allowsHitTesting(openProgress == 0)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(door.litCount <= 1
            ? String(localized: "CinéMatch verrouillé, \(door.litCount) étape sur \(door.stepCount) validée", bundle: .app)
            : String(localized: "CinéMatch verrouillé, \(door.litCount) étapes sur \(door.stepCount) validées", bundle: .app))
    }

    /// Le prochain à viser : le premier médaillon éteint en montant. C'est un
    /// index d'artéfact, jamais un compte — rien n'impose l'ordre d'allumage.
    private var nextIndex: Int? {
        Self.seats(for: door).firstIndex { door.artifact($0.key)?.done != true }
    }

    private func medallion(
        _ seat: (key: DoorArtifactKey, y: CGFloat, r: CGFloat), index: Int, scale s: CGFloat
    ) -> some View {
        let lit = door.artifact(seat.key)?.done == true
        let isNext = !isOpen && index == nextIndex
        // La monture occupe 70 % du PNG : l'image déborde du rayon voulu.
        let side = seat.r * 2.9 * s

        return Button {
            onArtifactTap(seat.key)
        } label: {
            Image(seat.key.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
                // La grammaire des badges verrouillés : même silhouette,
                // désaturée et assombrie en pierre tant que la condition tient.
                .saturation(lit ? 1 : 0)
                .brightness(lit ? 0 : -0.42)
                .shadow(color: Color(hex: seat.key.halo).opacity(lit ? 0.45 : 0), radius: seat.r * 0.55 * s)
                .overlay(alignment: .bottom) {
                    if isNext {
                        // Le prochain à viser : le point de lumière, seul emploi
                        // de l'accent sur cet écran, au sens « à faire » qu'il a
                        // partout ailleurs.
                        Rectangle()
                            .fill(Ink.light)
                            .frame(width: 4, height: 4)
                            .offset(y: 9 * s)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        .position(x: 195 * s, y: seat.y * s)
        // Le nom du format : sur la Porte des séries, « Films vus » était faux.
        .accessibilityLabel(seat.key.displayName(series: door.series))
        .accessibilityValue(
            lit
                ? String(localized: "validée", bundle: .app)
                : String(localized: "à faire", bundle: .app)
        )
        // Un indice dit ce qui se passe, pas le geste : VoiceOver annonce déjà
        // qu'on touche deux fois.
        .accessibilityHint(String(localized: "Montre comment la valider.", bundle: .app))
    }
}

/// Le trait de la porte, hors médaillons : tout ce qui ne change qu'avec la
/// jauge est dessiné d'un seul tenant.
private struct DoorCanvas: View, Animatable {
    let door: DoorState
    let isOpen: Bool
    let entry: DoorEntry?
    /// L'avancement de l'ouverture, **interpolé image par image**.
    ///
    /// C'est la raison d'être de la conformité à `Animatable` : un `Canvas` ne
    /// s'anime pas tout seul. SwiftUI interpole les modificateurs animables —
    /// opacité, décalage, échelle — mais jamais la lecture d'une variable dans
    /// un corps de vue : le dessin se referait une seule fois, à l'arrivée, et
    /// la porte sauterait ouverte sans qu'on voie rien. Déclarer la valeur
    /// animable fait rejouer le corps à chaque image, avec la valeur
    /// intermédiaire — et les battants tournent pour de bon.
    var openProgress: Double

    var animatableData: Double {
        get { openProgress }
        set { openProgress = newValue }
    }

    /// Le segment sous chaque médaillon suit **son** artéfact, la couronne ne
    /// vient qu'avec l'ouverture : la lumière du conduit raconte exactement ce
    /// que racontent les médaillons juste au-dessus, quel que soit l'ordre.
    private var litSegments: [Bool] {
        door.keys.map { door.artifact($0)?.done == true } + [isOpen]
    }

    var body: some View {
        Canvas { context, size in
            let s = size.width / 390

            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 0) -> Path {
                Path(
                    roundedRect: CGRect(x: x * s, y: y * s, width: w * s, height: h * s),
                    cornerRadius: r * s
                )
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * s, y: y * s)
            }
            func quad(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Path {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                path.addLine(to: c)
                path.addLine(to: d)
                path.closeSubpath()
                return path
            }
            func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }

            let bronze = Gradient(colors: [
                Color(hex: 0xD7AC6C), Color(hex: 0xA97C44),
                Color(hex: 0x6E4E26), Color(hex: 0x4A3418),
            ])
            let bronzeDeep = Gradient(colors: [
                Color(hex: 0x8A6437), Color(hex: 0x5E4223), Color(hex: 0x3B2A14),
            ])
            let gold = Gradient(colors: [
                Color(hex: 0xF6EACB), Color(hex: 0xE3C070),
                Color(hex: 0xA87C36), Color(hex: 0x6B4E1F),
            ])
            let enamel = Gradient(colors: [Color(hex: 0x17202C), Color(hex: 0x0B1119)])
            let filet = Color(hex: 0xE0B24A)

            func fillBronze(_ path: Path, deep: Bool = false, from: CGPoint, to: CGPoint) {
                context.fill(
                    path,
                    with: .linearGradient(deep ? bronzeDeep : bronze, startPoint: from, endPoint: to)
                )
            }

            // L'ambiance : une lueur de nuit derrière la porte, rien de plus.
            context.fill(
                Path(ellipseIn: CGRect(x: -20 * s, y: 20 * s, width: 430 * s, height: 500 * s)),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0x18222E).opacity(0.5), CineMatchInk.ground.opacity(0)]),
                    center: point(195, 214), startRadius: 0, endRadius: 250 * s
                )
            )

            // Le fronton en gradins.
            fillBronze(rect(142, 20, 106, 9), deep: true, from: point(142, 20), to: point(142, 29))
            fillBronze(rect(116, 29, 158, 9), deep: true, from: point(116, 29), to: point(116, 38))
            fillBronze(rect(94, 38, 202, 12), from: point(94, 38), to: point(296, 50))

            // Le chambranle et son liseré.
            fillBronze(rect(86, 50, 218, 334, r: 2), from: point(86, 50), to: point(304, 384))
            context.fill(rect(98, 62, 194, 314), with: .color(Color(hex: 0x070C12)))
            context.stroke(
                rect(99.5, 63.5, 191, 311),
                with: .color(Color(hex: 0xF6EACB).opacity(0.28)), lineWidth: 1 * s
            )

            // Le salon, au-delà du seuil : l'accueil lui-même, peint en
            // réduction. Dessiné avant les vantaux : ce sont eux qui le
            // découvrent en s'écartant, il n'apparaît pas.
            let p = max(0, min(1, openProgress))
            if p > 0.001 {
                context.drawLayer { layer in
                    layer.clip(to: rect(100, 62, 190, 314))
                    guard let entry else {
                        layer.fill(rect(100, 62, 190, 314), with: .color(CineMatchInk.ground))
                        return
                    }
                    layer.translateBy(x: entry.origin.x, y: entry.origin.y)
                    layer.scaleBy(x: 1 / entry.zoom, y: 1 / entry.zoom)
                    let painter = SalonPainter(
                        context: layer,
                        room: entry.room,
                        bleed: entry.room.width + entry.room.height,
                        series: door.series
                    )
                    painter.paint()
                    painter.paintMenuStill()
                }
            }

            // Les deux vantaux émaillés. Fermés, deux rectangles ; ouverts,
            // deux trapèzes vus de biais — c'est l'interpolation entre les deux
            // qui fait le battant, sans transformation 3D.
            let leftTR = lerp(point(193, 62), point(122, 74), p)
            let leftBR = lerp(point(193, 376), point(122, 366), p)
            let rightTL = lerp(point(197, 62), point(268, 74), p)
            let rightBL = lerp(point(197, 376), point(268, 366), p)
            let leftLeaf = quad(point(98, 62), leftTR, leftBR, point(98, 376))
            let rightLeaf = quad(rightTL, point(292, 62), point(292, 376), rightBL)

            context.fill(
                leftLeaf,
                with: .linearGradient(enamel, startPoint: point(98, 62), endPoint: point(98, 376))
            )
            context.fill(
                rightLeaf,
                with: .linearGradient(enamel, startPoint: point(197, 62), endPoint: point(197, 376))
            )
            if p < 0.02 {
                context.fill(rect(193, 62, 4, 314), with: .color(Color(hex: 0x05080D)))
            }
            // Le liseré d'or suit le battant : tracé sur le trapèze courant, il
            // reste juste à toutes les étapes de l'ouverture.
            context.stroke(leftLeaf, with: .color(filet.opacity(0.28)), lineWidth: 1 * s)
            context.stroke(rightLeaf, with: .color(filet.opacity(0.28)), lineWidth: 1 * s)

            // Les filets intérieurs et les carrés d'angle, propres à la porte
            // fermée : ils s'effacent dès qu'elle bouge plutôt que de glisser
            // de travers sur un battant en train de tourner.
            let stillShut = 1 - min(1, p * 2.5)
            for x in [104.0, 203.0] where stillShut > 0.01 {
                context.stroke(rect(x, 68, 83, 302), with: .color(filet.opacity(0.28 * stillShut)), lineWidth: 1 * s)
                context.stroke(rect(x + 6, 74, 71, 290), with: .color(filet.opacity(0.13 * stillShut)), lineWidth: 1 * s)
                for (cx, cy) in [(x - 1.5, 66.5), (x + 80.5, 66.5), (x - 1.5, 368.5), (x + 80.5, 368.5)] {
                    context.fill(rect(cx, cy, 3, 3), with: .color(filet.opacity(0.55 * stillShut)))
                }
            }

            // La lumière du seuil, à l'instant qui précède l'ouverture.
            if isOpen, p < 0.02 {
                context.fill(
                    rect(190, 62, 10, 314),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(hex: 0xF7EFD9).opacity(0), location: 0),
                            .init(color: Color(hex: 0xF7EFD9).opacity(0.9), location: 0.5),
                            .init(color: Color(hex: 0xF7EFD9).opacity(0), location: 1),
                        ]),
                        startPoint: point(190, 219), endPoint: point(200, 219)
                    )
                )
            }

            // Les poignées, une par vantail, et les gonds côté chambranle :
            // c'est ce qui dit les deux battants.
            for x in [153.2, 229.2] where stillShut > 0.01 {
                for cy in [218.0, 290.0] {
                    let rosette = Path(ellipseIn: CGRect(
                        x: (x + 3.8 - 4.5) * s, y: (cy - 4.5) * s, width: 9 * s, height: 9 * s
                    ))
                    fillBronze(rosette, from: point(x - 1, cy - 5), to: point(x + 8, cy + 5))
                }
                let bar = rect(x, 214, 7.6, 80, r: 3.8)
                context.fill(bar, with: .linearGradient(gold, startPoint: point(x, 214), endPoint: point(x + 8, 294)))
                context.stroke(bar, with: .color(Color(hex: 0x05080D).opacity(0.8)), lineWidth: 0.8 * s)
                var highlight = Path()
                highlight.move(to: point(x + 2.2, 220))
                highlight.addLine(to: point(x + 2.2, 288))
                context.stroke(highlight, with: .color(Color(hex: 0xF6EACB).opacity(0.5)), lineWidth: 1 * s)
            }
            for x in [98.0, 285.0] {
                for y in [100.0, 211.0, 322.0] {
                    let hinge = rect(x, y, 7, 16, r: 1)
                    fillBronze(hinge, from: point(x, y), to: point(x + 7, y + 16))
                }
            }

            // Les rivets du chambranle.
            for y in stride(from: 76.0, through: 364.0, by: 36) {
                for x in [92.0, 298.0] {
                    context.fill(
                        Path(ellipseIn: CGRect(x: (x - 1.6) * s, y: (y - 1.6) * s, width: 3.2 * s, height: 3.2 * s)),
                        with: .color(Color(hex: 0xD7AC6C))
                    )
                }
            }
            for x in [112.0, 144.0, 246.0, 278.0] {
                context.fill(
                    Path(ellipseIn: CGRect(x: (x - 1.6) * s, y: 54.4 * s, width: 3.2 * s, height: 3.2 * s)),
                    with: .color(Color(hex: 0xD7AC6C))
                )
            }

            // Le montant central, la serrure. Elle disparaît avec l'ouverture :
            // une serrure n'a plus de sens sur une porte qu'on a gagnée.
            if stillShut > 0.01 {
                context.drawLayer { inner in
                    inner.opacity = stillShut
                    inner.fill(
                        rect(175, 12, 40, 364),
                        with: .linearGradient(
                            bronzeDeep, startPoint: point(175, 12), endPoint: point(175, 376)
                        )
                    )
                    inner.stroke(
                        rect(176, 13, 38, 362),
                        with: .color(Color(hex: 0xF6EACB).opacity(0.2)), lineWidth: 1 * s
                    )
                    inner.fill(rect(191, 16, 8, 356), with: .color(Color(hex: 0x070C12)))

                    // Le conduit, segment par segment.
                    let lit = litSegments
                    for (index, segment) in DoorSceneView.conduits(for: door).enumerated()
                    where index < lit.count && lit[index] {
                        inner.fill(
                            rect(192.7, segment.y, 4.6, segment.h),
                            with: .color(Color(hex: 0xF2E6C4).opacity(0.9))
                        )
                    }
                }
            }

            // La clé de voûte : le C de la Salle, embrasé au dernier médaillon.
            if isOpen {
                context.fill(
                    Path(ellipseIn: CGRect(x: 180 * s, y: 20 * s, width: 30 * s, height: 30 * s)),
                    with: .radialGradient(
                        Gradient(colors: [Color(hex: 0xFFD98A).opacity(0.55), Color(hex: 0xFFD98A).opacity(0)]),
                        center: point(195, 35), startRadius: 0, endRadius: 15 * s
                    )
                )
            }
            var crown = Path()
            crown.addArc(
                center: point(195, 35), radius: 6.8 * s,
                startAngle: .degrees(-42), endAngle: .degrees(42), clockwise: true
            )
            context.stroke(
                crown,
                with: .color(isOpen ? Color(hex: 0xF6EACB) : Color(hex: 0xD7AC6C).opacity(0.55)),
                style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round)
            )

            // Le sol : la plinthe, le jour sous la porte, l'ombre portée.
            fillBronze(rect(86, 376, 218, 8), deep: true, from: point(86, 376), to: point(86, 384))
            if door.litCount > 0 {
                context.fill(
                    rect(100, 385, 190, 4),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(hex: 0xF7EFD9).opacity(0.16 + 0.12 * Double(door.litCount)),
                            Color(hex: 0xF7EFD9).opacity(0),
                        ]),
                        startPoint: point(100, 385), endPoint: point(100, 389)
                    )
                )
            }
            context.fill(
                Path(ellipseIn: CGRect(x: 45 * s, y: 385 * s, width: 300 * s, height: 14 * s)),
                with: .color(Color(hex: 0x05080D).opacity(0.8))
            )

            // La lumière qui déborde sur le sol, une fois le seuil franchi.
            if p > 0.01 {
                context.fill(
                    quad(point(108, 384), point(282, 384), point(322, 460), point(68, 460)),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(hex: 0xBFD9F0).opacity(0.22 * p),
                            Color(hex: 0xBFD9F0).opacity(0),
                        ]),
                        startPoint: point(195, 384), endPoint: point(195, 460)
                    )
                )
            }
        }
    }
}

// MARK: - Le raccord avec l'accueil

/// Le salon que la porte découvre, et le travelling qui y entre.
///
/// La porte ne s'ouvre pas sur un décor : elle s'ouvre sur l'accueil lui-même.
/// Le salon est peint à la géométrie exacte de `CineMatchHomeView` (même cadre,
/// même en-tête), réduit de l'échelle du travelling et centré dans l'embrasure.
/// Le travelling l'agrandit d'autant, autour du seul point qui ramène son coin
/// sur celui de l'accueil : à la dernière image, le salon peint recouvre
/// l'accueil au point près, et le fondu qui suit ne fait apparaître que le
/// bandeau du scénario.
private struct DoorEntry {
    /// L'accueil, tel qu'il sera mis en page.
    let room: SalonGeometry
    /// L'agrandissement final du travelling ; le salon est peint à son inverse.
    let zoom: CGFloat
    /// Le coin haut gauche du salon peint, en points, dans le repère de la scène.
    let origin: CGPoint
    /// Le point fixe du travelling, en fraction de la scène.
    let anchor: UnitPoint

    /// L'embrasure une fois les battants ouverts, dans le repère de 390 : de
    /// 122 à 268 en largeur, moins un point de chaque côté pour que le liseré
    /// d'or des battants sorte du cadre avec eux.
    private static let clearWidth: CGFloat = 144
    private static let clearTop: CGFloat = 62
    private static let clearHeight: CGFloat = 314

    /// - Parameters:
    ///   - sceneFrame: la scène de la porte, avant agrandissement.
    ///   - roomFrame: le cadre de l'accueil, barre d'état comprise.
    ///   - bottomInset: ce que l'écran compte encore sous ce cadre.
    ///   - headerBottom: le bas de l'en-tête.
    ///   Les cadres en coordonnées globales.
    init?(sceneFrame: CGRect, roomFrame: CGRect, bottomInset: CGFloat, headerBottom: CGFloat) {
        guard sceneFrame.width > 0, sceneFrame.height > 0,
              roomFrame.width > 0, roomFrame.height > 0 else { return nil }
        let s = sceneFrame.width / 390
        let zoom = max(
            roomFrame.width / (Self.clearWidth * s),
            // L'embrasure est centrée sur l'accueil : pour couvrir ce qui
            // dépasse en bas, elle grandit d'autant des deux côtés.
            (roomFrame.height + 2 * bottomInset) / (Self.clearHeight * s)
        )
        guard zoom.isFinite, zoom > 1.01 else { return nil }

        let origin = CGPoint(
            x: 195 * s - roomFrame.width / (2 * zoom),
            y: (Self.clearTop + Self.clearHeight / 2) * s - roomFrame.height / (2 * zoom)
        )
        // Un agrandissement Z de point fixe A envoie p sur A + Z·(p − A). On
        // cherche A tel que le coin du salon peint tombe sur celui de l'accueil.
        let target = CGPoint(x: roomFrame.minX - sceneFrame.minX, y: roomFrame.minY - sceneFrame.minY)
        let fixed = CGPoint(
            x: (zoom * origin.x - target.x) / (zoom - 1),
            y: (zoom * origin.y - target.y) / (zoom - 1)
        )

        self.room = SalonGeometry(
            width: roomFrame.width,
            height: roomFrame.height,
            chromeBottom: max(0, headerBottom - roomFrame.minY),
            stripHeight: SalonGeometry.typicalStripHeight
        )
        self.zoom = zoom
        self.origin = origin
        self.anchor = UnitPoint(x: fixed.x / sceneFrame.width, y: fixed.y / sceneFrame.height)
    }
}

// MARK: - La feuille de détail

/// Ce qu'un artéfact demande, et où le gagner. Toucher un médaillon ouvre sa
/// feuille : la condition, la progression réelle, une phrase qui dit la
/// conséquence, et un bouton qui renvoie exactement là où le manque se comble.
private struct DoorArtifactSheet: View {
    let artifactKey: DoorArtifactKey
    let door: DoorState
    let lovedCount: Int
    let onAction: () -> Void

    private var artifact: DoorArtifact? { door.artifact(artifactKey) }

    /// Le compte montré : pour le Cœur, la bibliothèque locale est plus
    /// fraîche que la dernière réponse du serveur.
    private var current: Int {
        artifactKey == .coeur
            ? max(lovedCount, artifact?.current ?? 0)
            : artifact?.current ?? 0
    }

    private var target: Int { artifact?.target ?? 0 }
    private var isDone: Bool { artifact?.done == true || (target > 0 && current >= target) }

    private var rank: Int {
        (door.keys.firstIndex(of: artifactKey) ?? 0) + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image(artifactKey.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .saturation(isDone ? 1 : 0)
                    .brightness(isDone ? 0 : -0.42)
                    .shadow(color: Color(hex: artifactKey.halo).opacity(isDone ? 0.45 : 0), radius: 10)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Étape \(rank) sur \(door.stepCount)", bundle: .app)
                        .planLabel()
                        .foregroundStyle(Color(hex: artifactKey.hue))
                    Text(artifactKey.displayName(series: door.series))
                        .planTitle(22)
                        .foregroundStyle(Ink.ink)
                }

                Spacer(minLength: 0)
            }

            Text(artifactKey.condition(in: door))
                .planFont(15, weight: .medium)
                .foregroundStyle(Ink.ink)
                .padding(.top, 22)

            HStack(spacing: 12) {
                tintedRule
                Text(progressText)
                    .planLabel()
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
            }
            .padding(.top, 12)

            Text(artifactKey.consequence(series: door.series))
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            Spacer(minLength: 16)

            PlanButton(title: artifactKey.actionTitle, action: onAction)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 22)
        .padding(.bottom, Metrics.margin)
        .presentationBackground(CineMatchInk.ground)
    }

    /// La jauge tracée de l'app, dans la teinte de l'artéfact : la mesure se
    /// lit, elle ne se remplit pas — seule la couleur de données change.
    private var tintedRule: some View {
        let fraction = target > 0 ? min(1, max(0, Double(current) / Double(target))) : 0
        let tint = Color(hex: artifactKey.hue)

        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Ink.rule)
                    .frame(height: 1)
                Rectangle()
                    .fill(tint)
                    .frame(width: max(1, proxy.size.width * fraction), height: 1)
                if fraction > 0, fraction < 1 {
                    Rectangle()
                        .fill(tint)
                        .frame(width: 1, height: 5)
                        .offset(x: max(0, proxy.size.width * fraction - 0.5))
                }
            }
            .frame(height: 5)
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }

    private var progressText: String {
        String(localized: "\(min(current, target)) sur \(target)", bundle: .app)
    }
}

// MARK: - Ce que chaque artéfact raconte

extension DoorArtifactKey: Identifiable {
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .memoire: String(localized: "Films vus", bundle: .app)
        case .eventail: String(localized: "Genres variés", bundle: .app)
        case .coeur: String(localized: "Coups de cœur", bundle: .app)
        case .deceptions: String(localized: "Déceptions", bundle: .app)
        }
    }

    /// Le nom de l'étape, dans le format de la Porte.
    func displayName(series: Bool) -> String {
        guard series else { return displayName }
        switch self {
        case .memoire: return String(localized: "Séries vues", bundle: .app)
        default: return displayName
        }
    }

    /// La conséquence, dans le format de la Porte.
    func consequence(series: Bool) -> String {
        guard series else { return consequence }
        switch self {
        case .memoire:
            return String(localized: "Plus tu ajoutes de séries que tu as vues, mieux on connaît tes goûts.", bundle: .app)
        case .eventail:
            return String(localized: "Avec des genres variés, on voit aussi ce que tu aimes moins.", bundle: .app)
        case .coeur:
            return String(localized: "Avec tes saisons préférées, on sait ce qui te plaît le plus.", bundle: .app)
        case .deceptions:
            return consequence
        }
    }

    /// La condition, avec les seuils que le serveur mesure vraiment.
    func condition(in door: DoorState) -> String {
        let target = door.artifact(self)?.target ?? 0
        if door.series {
            switch self {
            case .memoire:
                return String(localized: "\(target) séries dans ta galerie", bundle: .app)
            case .eventail:
                return String(localized: "Des séries de \(target) genres différents", bundle: .app)
            case .coeur:
                return String(localized: "\(target) saisons en coup de cœur", bundle: .app)
            case .deceptions:
                break
            }
        }
        switch self {
        case .memoire:
            return String(localized: "\(target) films dans ta galerie", bundle: .app)
        case .eventail:
            return String(localized: "Des films de \(target) genres différents", bundle: .app)
        case .coeur:
            return String(localized: "\(target) coups de cœur dans ta galerie", bundle: .app)
        case .deceptions:
            return String(localized: "\(target) films de ta galerie passés en revue", bundle: .app)
        }
    }

    /// La conséquence — jamais le mécanisme.
    var consequence: String {
        switch self {
        case .memoire:
            String(localized: "Plus tu ajoutes de films que tu as vus, mieux on connaît tes goûts.", bundle: .app)
        case .eventail:
            String(localized: "Avec des genres variés, on voit aussi ce que tu aimes moins.", bundle: .app)
        case .coeur:
            String(localized: "Avec tes coups de cœur, on sait ce qui te plaît le plus.", bundle: .app)
        case .deceptions:
            String(localized: "Avec les films qui t'ont déçu, on sait ce qu'il ne faut pas te proposer.", bundle: .app)
        }
    }

    /// Là où le manque se comble.
    var actionTitle: String {
        switch self {
        case .coeur: String(localized: "Choisir mes coups de cœur", bundle: .app)
        case .deceptions: String(localized: "Dire ce qui m'a déçu", bundle: .app)
        default: String(localized: "Ouvrir Découvrir", bundle: .app)
        }
    }
}

#Preview("La porte") {
    ZStack {
        CineMatchInk.ground.ignoresSafeArea()
        CineMatchGateView(
            door: .initial,
            isMeasured: false,
            lovedCount: 0,
            onProfileTap: {},
            onDiscover: {},
            onLovePicker: {},
            onDeceptionGrid: {},
            onEnter: {}
        )
    }
    .environmentObject(UserProfileStore())
    .environmentObject(SocialStore())
}
