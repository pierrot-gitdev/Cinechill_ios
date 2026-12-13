//
//  SwipeGuideOverlay.swift
//  Cinechill_iOS
//

import SwiftUI

/// L'aide aux gestes de « Découvrir » : une planche au milieu de l'écran, une
/// carte qui part, et la destination qui s'allume.
///
/// Elle remplace `SwipeIntroSequence`, qui jouait la démonstration **sur la vraie
/// carte du dessus**. C'était sa force — rien à raccorder à la fin — et sa
/// faiblesse : une carte qui part toute seule au moment où l'écran s'ouvre ne se
/// distingue pas d'un classement qu'on aurait déclenché par erreur, et il fallait
/// tout un appareillage pour la suspendre, la reprendre et ne pas la rejouer. Ici
/// c'est une planche, posée sur un voile : ce qui bouge est un schéma, pas le
/// film de quelqu'un.
///
/// Trois décisions la tiennent :
/// - **La carte est un schéma, jamais une affiche réelle.** À 92 pt de large un
///   titre ne se lirait pas, et une vraie affiche laisserait croire que ce
///   film-là vient d'être rangé.
/// - **Les mots et la colonne sont ceux du deck.** Le tampon à gauche et en
///   haut, les trois réponses à droite, et le point du doigt qui monte et
///   descend devant elles : c'est ce qui fait que le geste se transpose à la
///   vraie carte sans réapprentissage.
/// - **La séquence tourne en boucle.** On n'arrive pas forcément sur la planche
///   au premier temps, et le geste qu'on cherche est souvent celui qui vient de
///   passer. Chaque tour se termine par un arrêt d'une seconde, toutes les lignes
///   allumées : c'est là que la planche se lit d'un coup d'œil, avant que la
///   lumière ne redescende la liste au tour suivant.
struct SwipeGuideOverlay: View {
    /// Le drapeau « déjà vue ». La version change quand un geste change : ceux
    /// qui avaient appris les anciens revoient la planche une fois.
    static let seenKey = "swipe.guideSeen.v2"

    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var offset: CGSize = .zero
    @State private var intensity: Double = 0
    @State private var scale: CGFloat = 1
    @State private var cardOpacity: Double = 1
    /// Le cœur du double tap, posé sur la carte.
    @State private var showsLove = false
    /// Les trois réponses, et celle que le doigt désigne.
    @State private var showsAnswers = false
    @State private var litAnswer: SwipeAnswer = .seen
    /// Le doigt du schéma, devant la colonne.
    @State private var fingerHeight: CGFloat = 0
    /// Le geste en cours de démonstration.
    @State private var current: Move?
    /// Les gestes déjà montrés : leur ligne reste allumée.
    @State private var revealed: Set<Move> = []
    /// L'entrée de la planche elle-même.
    @State private var isPresented = false

    private static let cardWidth: CGFloat = 88
    /// La scène est plus haute que la carte de ce qu'il faut pour que le geste
    /// vers le haut se voie **sans que le tampon soit rogné** : c'est l'axe
    /// contraint, les deux sorties latérales ont de la place de reste.
    private static let stageHeight: CGFloat = 180
    private static let answerSpacing: CGFloat = 46

    private var cardHeight: CGFloat { Self.cardWidth * 1.62 }

    var body: some View {
        ZStack {
            Ink.ground.opacity(0.78)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)

            panel
                .planScrollsIfNeeded()
                .scaleEffect(isPresented || reduceMotion ? 1 : 0.96)
                .opacity(isPresented ? 1 : 0)
        }
        .task {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { isPresented = true }
            await play()
        }
    }

    // MARK: - La planche

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Comment ça marche", bundle: .app)
                .planTitle(21)
                .foregroundStyle(Ink.ink)

            stage
                .padding(.top, 16)

            PlanEdge(tint: Ink.rule)
                .padding(.top, 16)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Move.allCases, id: \.self) { move in
                    row(move)
                }
            }

            PlanButton(title: String(localized: "Compris", bundle: .app), height: Metrics.control) {
                onClose()
            }
            .padding(.top, 20)
        }
        .padding(22)
        .frame(maxWidth: 330)
        .background(Ink.ground)
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .padding(.horizontal, Metrics.margin)
        .accessibilityElement(children: .contain)
        // Modale pour VoiceOver : sans quoi on naviguait jusqu'au deck derrière
        // le voile, et le geste d'échappement ne fermait rien.
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// La scène. Elle est **clippée** : la carte sort du cadre par le bord vers
    /// lequel on balaie, et c'est cette sortie — pas une flèche posée à côté — qui
    /// dit où le geste emmène le film.
    private var stage: some View {
        // Le même pivot que sous le doigt, main posée en haut : le geste montré et
        // le geste réel ont le même poids.
        let pivot = SwipeMotion.pivot(for: offset, grabbedHigh: true)

        return schematicCard
            .overlay { stamp }
            .overlay { SwipeLoveBurst(isOn: showsLove, side: 40) }
            .scaleEffect(scale)
            .offset(offset)
            .rotationEffect(.degrees(pivot.angle), anchor: pivot.anchor)
            .opacity(cardOpacity)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) { answers }
            .frame(height: Self.stageHeight)
            .clipped()
            .accessibilityHidden(true)
    }

    /// La colonne du deck en petit, et le doigt qui la parcourt. Le doigt est ce
    /// qui manquait à un schéma : sans lui, trois réponses côte à côte ne disent
    /// pas qu'on les choisit en montant ou en descendant.
    private var answers: some View {
        SwipeAnswerColumn(
            lit: litAnswer, rowWidth: 104, rowHeight: 30,
            spacing: Self.answerSpacing, fontSize: 11
        )
        // La taille du schéma ne suit pas le texte agrandi : la légende, elle,
        // le suit, et dit la même chose.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .overlay(alignment: .trailing) {
            Circle()
                .fill(Ink.ink3)
                .overlay(Circle().strokeBorder(Ink.ground, lineWidth: 2))
                .frame(width: 18, height: 18)
                .offset(x: -6, y: fingerHeight)
        }
        // Un cran plus haut que le milieu : le titre du schéma reste visible,
        // comme sur la vraie carte.
        .offset(y: -8)
        .opacity(showsAnswers ? 1 : 0)
    }

    /// Le schéma d'une carte du deck : l'affiche, le filet, la plaque de légende
    /// réduite à ses deux lignes. Les mêmes proportions que la vraie — 1/1,62 —
    /// pour que ce soit reconnaissable comme elle.
    private var schematicCard: some View {
        VStack(spacing: 0) {
            ZStack {
                Rectangle().fill(Ink.ground)
                CinechillHallIconView(.salle)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(Ink.ink3.opacity(0.5))
            }

            PlanEdge(tint: Ink.ruleSet)

            VStack(alignment: .leading, spacing: 5) {
                Rectangle().fill(Ink.ink2).frame(width: 46, height: 2)
                Rectangle().fill(Ink.ink3).frame(width: 27, height: 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .padding(.vertical, 11)
        }
        .frame(width: Self.cardWidth, height: cardHeight)
        .background(Ink.ground)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(borderTint, lineWidth: 1)
        )
    }

    private var borderTint: Color {
        guard let verdict = current?.direction.verdict, intensity > 0 else { return Ink.ruleSet }
        return verdict.tint.opacity(intensity)
    }

    /// Le tampon du deck, à l'échelle de la vignette. L'interlettrage et le corps
    /// sont réduits — `planLabel` à 10 pt et 1,8 d'approche déborderait d'une
    /// carte de 92 pt — mais le dessin et les mots sont ceux qu'on retrouvera
    /// sur la vraie carte. Il ne sert qu'à gauche et en haut : à droite, la
    /// colonne des réponses parle, et le double tap a son cœur.
    @ViewBuilder
    private var stamp: some View {
        if let direction = current?.direction, direction != .right {
            let verdict = direction.verdict
            HStack(spacing: 5) {
                if verdict.isFilled {
                    PlanLight(tint: verdict.tint)
                } else {
                    PlanLightOutline(tint: verdict.tint)
                }
                Text(direction.title)
                    .planFont(8, weight: .semibold)
                    .tracking(1.1)
                    .textCase(.uppercase)
            }
            .foregroundStyle(verdict.tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                Ink.ground.opacity(0.9),
                in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(verdict.tint.opacity(0.7), lineWidth: 1)
            )
            .padding(7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: verdict.alignment)
            .opacity(intensity)
        }
    }

    // MARK: - Les lignes

    /// Une ligne de la légende. Elle s'allume au moment où le schéma montre son
    /// geste, et ne s'éteint plus avant la fin du tour.
    ///
    /// Allumée, elle passe à l'encre pleine — y compris « Passer », dont la
    /// teinte d'ardoise dit ailleurs que le film ne se range nulle part. Dans
    /// une légende, cette nuance ferait lire la ligne comme « pas encore
    /// montrée » : la valeur y sert à distinguer le vu du à venir.
    private func row(_ move: Move) -> some View {
        let isLit = revealed.contains(move) || current == move
        // Aux tailles d'accessibilité, le nom et la conséquence ne tiennent
        // plus côte à côte dans 286 pt : « Il reviendra plus tard » se coupait.
        // La conséquence passe alors sous le nom, en entier.
        let stacked = dynamicTypeSize.isAccessibilitySize

        return HStack(alignment: stacked ? .firstTextBaseline : .center, spacing: 11) {
            Group {
                if move == .love {
                    SwipeDoubleTapGlyph(side: 13)
                } else {
                    SwipeArrowGlyph(direction: move.arrow, side: 13)
                }
            }
            .foregroundStyle(isLit ? Ink.ink : Ink.ink3)

            let title = Text(move.title)
                .planLabel()
                .foregroundStyle(isLit ? Ink.ink : Ink.ink2)
            let outcome = Text(move.outcome)
                .planFont(12)
                .foregroundStyle(isLit ? Ink.ink : Ink.ink2)

            if stacked {
                VStack(alignment: .leading, spacing: 4) {
                    title
                    outcome.fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            } else {
                title
                Spacer(minLength: 10)
                outcome
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(.vertical, stacked ? 6 : 0)
        .frame(minHeight: 36)
        .opacity(isLit ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(move.title). \(move.outcome)")
    }

    // MARK: - La séquence

    private func play() async {
        try? await Task.sleep(for: .milliseconds(340))
        guard !Task.isCancelled else { return }

        // Mouvement réduit : la légende allumée d'un coup, et le schéma posé sur
        // le seul geste qui ne se devine pas au mot, les trois réponses.
        guard !reduceMotion else {
            offset = Move.seen.hold(width: Self.cardWidth, height: cardHeight)
            withAnimation(SwipeMotion.reveal) {
                revealed = Set(Move.allCases)
                showsAnswers = true
            }
            return
        }

        // La séquence tourne tant que la planche est ouverte : on n'arrive pas
        // forcément dessus au premier temps, et le geste qu'on cherche est parfois
        // celui qui vient de passer. `task` est annulée au retrait de la vue, ce
        // qui met fin à la boucle sans qu'on ait à la surveiller.
        while !Task.isCancelled {
            for move in Move.demonstrated {
                await demonstrate(move)
                guard !Task.isCancelled else { return }
            }

            // Un temps d'arrêt avec toutes les lignes allumées : c'est le résumé
            // du tour, et le seul moment où la planche se lit d'un coup d'œil.
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }

            // Les lignes s'éteignent pour que la lumière puisse redescendre la
            // liste au tour suivant : des lignes déjà allumées ne diraient plus
            // quel geste est en train d'être joué.
            withAnimation(SwipeMotion.reveal) { revealed = [] }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
        }
    }

    /// La carte tenue à droite, le doigt passe sur les trois réponses : tout
    /// droit, plus haut, plus bas, puis il revient au milieu avant de lâcher.
    /// Chaque ligne de la légende s'allume avec sa réponse.
    private func walkThroughAnswers() async {
        litAnswer = .seen
        fingerHeight = 0
        withAnimation(.easeOut(duration: 0.12)) { showsAnswers = true }

        let steps: [(answer: SwipeAnswer, height: CGFloat, move: Move)] = [
            (.seen, 0, .seen),
            (.loved, -Self.answerSpacing, .loved),
            (.disliked, Self.answerSpacing, .disliked),
            (.seen, 0, .seen),
        ]
        for step in steps {
            withAnimation(.easeInOut(duration: 0.24)) { fingerHeight = step.height }
            // La réponse s'allume quand le doigt y est, pas au départ.
            try? await Task.sleep(for: .milliseconds(step.answer == litAnswer ? 60 : 190))
            guard !Task.isCancelled else { return }
            litAnswer = step.answer
            withAnimation(SwipeMotion.reveal) {
                current = step.move
                _ = revealed.insert(step.move)
            }
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled else { return }
        }
    }

    /// Un temps de la séquence : la carte glisse jusqu'au seuil avec son tampon,
    /// sort par son bord, sa ligne s'allume, et la carte suivante remonte.
    private func demonstrate(_ move: Move) async {
        withAnimation(SwipeMotion.reveal) { current = move }

        if move == .love {
            // Deux taps : la carte s'enfonce deux fois, puis le cœur s'y pose.
            // Elle part ensuite à droite, comme un « vu » : c'est bien en
            // galerie que le film se range.
            for _ in 0 ..< 2 {
                withAnimation(.easeOut(duration: 0.08)) { scale = 0.93 }
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { scale = 1 }
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { return }
            }
            withAnimation(SwipeLoveBurst.pop) {
                showsLove = true
                intensity = 1
            }
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }
        } else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.76)) {
                offset = move.hold(width: Self.cardWidth, height: cardHeight)
                intensity = 1
            }
            if move == .seen {
                await walkThroughAnswers()
            } else {
                // Le temps de lire le tampon. Sans cette pause, le verdict passe
                // sous l'œil et le geste n'apprend rien.
                try? await Task.sleep(for: .milliseconds(520))
            }
            guard !Task.isCancelled else { return }
        }

        withAnimation(SwipeMotion.flight) {
            offset = move.exit(width: Self.cardWidth, height: cardHeight)
            showsAnswers = false
        }
        // La ligne s'allume pendant que la carte finit de sortir : c'est cette
        // simultanéité qui fait lire le rangement comme la conséquence du geste,
        // et non comme une étape de plus.
        withAnimation(SwipeMotion.lock) { _ = revealed.insert(move) }
        withAnimation(.easeOut(duration: 0.12).delay(0.14)) { cardOpacity = 0 }
        try? await Task.sleep(for: .milliseconds(280))
        guard !Task.isCancelled else { return }

        // La remise au centre se fait hors champ, sans animation : ce qui remonte
        // est la carte suivante, pas la même qui reviendrait sur ses pas.
        current = nil
        offset = .zero
        intensity = 0
        showsLove = false
        scale = 0.96

        // Une frame de battement, sinon SwiftUI regroupe la remise à zéro et
        // l'animation qui suit dans la même passe : la carte réapparaîtrait déjà
        // à sa taille, sans remonter.
        try? await Task.sleep(for: .milliseconds(16))
        guard !Task.isCancelled else { return }

        withAnimation(.easeOut(duration: 0.24)) {
            cardOpacity = 1
            scale = 1
        }
        try? await Task.sleep(for: .milliseconds(150))
    }
}

// MARK: - Les gestes enseignés

/// Les lignes de la légende, dans l'ordre où on les enseigne : les trois
/// réponses de droite d'abord, puisque Découvrir sert à dire ce qu'on a vu,
/// puis la watchlist, puis passer. Le double tap ferme la liste : c'est un
/// raccourci, il ne s'apprend qu'une fois le reste connu. La lumière descend
/// la liste au lieu d'y sauter.
///
/// Le geste enseigné n'est pas une notion propre à l'aide : c'est une
/// `SwipeDirection`, avec son verdict, son mot et sa flèche. `Move` n'ajoute que
/// ce qui appartient à la planche — la conséquence en clair, et la géométrie de
/// la scène.
private enum Move: CaseIterable, Hashable {
    case seen, loved, disliked, up, left, love

    /// Ce que le schéma joue. Les trois réponses tiennent dans un seul geste.
    static let demonstrated: [Move] = [.seen, .up, .left, .love]

    var direction: SwipeDirection {
        switch self {
        case .seen, .loved, .disliked, .love: .right
        case .left: .left
        case .up: .up
        }
    }

    var arrow: SwipeArrow.Direction {
        switch self {
        case .loved: .rightThenUp
        case .disliked: .rightThenDown
        case .seen, .up, .left, .love: direction.arrow
        }
    }

    /// Le nom de la ligne : le mot qu'on lira sur la carte.
    var title: String {
        switch self {
        case .seen, .up, .left: direction.title
        case .loved: SwipeAnswer.loved.title
        case .disliked: SwipeAnswer.disliked.title
        case .love: String(localized: "Coup de cœur", bundle: .app)
        }
    }

    /// Ce qui arrive au film, ou le geste quand le nom dit déjà le reste.
    var outcome: String {
        switch self {
        case .seen: String(localized: "À droite", bundle: .app)
        case .loved: String(localized: "À droite, puis monte", bundle: .app)
        case .disliked: String(localized: "À droite, puis descends", bundle: .app)
        case .up: String(localized: "Dans ta watchlist", bundle: .app)
        case .left: String(localized: "Il reviendra plus tard", bundle: .app)
        case .love: String(localized: "Touche deux fois", bundle: .app)
        }
    }

    /// Le point d'arrêt du geste : assez loin pour que le verdict soit acquis,
    /// assez près pour que la carte reste **entière** dans la scène — c'est là
    /// qu'on lit le tampon, il ne peut pas être coupé.
    ///
    /// La montée est donnée en points et non en fraction de la carte : la marge
    /// au-dessus d'elle est ce que la scène a de plus rare, et une proportion la
    /// dépasserait dès que la vignette grandirait.
    func hold(width: CGFloat, height: CGFloat) -> CGSize {
        switch self {
        case .seen, .loved, .disliked: CGSize(width: width * 0.62, height: 6)
        case .left: CGSize(width: -width * 0.62, height: 6)
        case .up: CGSize(width: 0, height: -21)
        case .love: .zero
        }
    }

    /// La sortie : franchement hors de la scène, qui la coupe.
    func exit(width: CGFloat, height: CGFloat) -> CGSize {
        switch self {
        case .seen, .loved, .disliked, .love: CGSize(width: width + 240, height: 34)
        case .left: CGSize(width: -(width + 240), height: 34)
        case .up: CGSize(width: 0, height: -(height + 130))
        }
    }
}

#Preview("L'aide aux gestes") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        SwipeGuideOverlay(onClose: {})
    }
}
