//
//  OnboardingGesturesPage.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les gestes de Découvrir, joués tout seuls sur une carte : on regarde, on ne
/// fait rien. Une légende de quatre lignes s'allume au même rythme et dit, pour
/// chaque geste, ce qu'il répond.
///
/// La carte est la vraie (`SwipeCardView`), et la colonne des trois réponses
/// aussi : celles qu'on trouvera en arrivant sur Découvrir, une seconde plus
/// tard.
struct OnboardingGesturesPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Gesture: CaseIterable {
        case seen, watchlist, skip, love
    }

    @State private var index = 0
    @State private var active: Gesture?
    @State private var drag: CGSize = .zero
    @State private var isArmed = false
    @State private var isLoved = false
    /// La réponse désignée pendant que la carte est tenue à droite.
    @State private var answer: SwipeAnswer?
    @State private var press: CGFloat = 1
    @State private var cardOpacity: Double = 1
    /// La carte du dessous vient de passer devant : elle part de sa pose de
    /// carte du dessous et s'avance.
    @State private var isPromoting = false

    private var deck: [OnboardingFilm] { OnboardingFilms.gestureDeck }

    var body: some View {
        GeometryReader { proxy in
            // La carte prend ce que le titre et la légende laissent, dans la
            // proportion de Découvrir.
            let cardHeight = max(110, min(270, proxy.size.height - 440))
            let cardSize = CGSize(width: cardHeight / 1.62, height: cardHeight)

            VStack(alignment: .leading, spacing: 0) {
                OnboardingHeading(
                    eyebrow: String(localized: "Découvrir", bundle: .app),
                    title: String(localized: "Swipe pour remplir ta galerie.", bundle: .app),
                    text: String(localized: "On te montre des films un par un. Tu nous dis lesquels tu as vus, et ce que tu en as pensé.", bundle: .app)
                )

                stack(size: cardSize)
                    .frame(maxWidth: .infinity)
                    .frame(height: cardSize.height + 10)
                    .padding(.top, 26)
                    .accessibilityHidden(true)

                legend
                    .padding(.top, 20)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 16)
            // La carte cède jusqu'à 110 pt ; au-delà, en texte agrandi sur un
            // petit écran, la page défile plutôt que de passer sous le bouton.
            .planScrollsIfNeeded()
        }
        .task { await play() }
    }

    // MARK: - La carte

    private func stack(size: CGSize) -> some View {
        let front = deck[index % deck.count]
        let back = deck[(index + 1) % deck.count]

        return ZStack {
            // Le repère de gauche, hors de la carte : sur une carte de 165 pt,
            // ceux de la boussole se serraient l'un contre l'autre, et la carte
            // partait sans qu'on voie de quel côté.
            HStack(spacing: 0) {
                skipCue
                Color.clear.frame(width: size.width)
                Color.clear.frame(maxWidth: .infinity)
            }

            card(back)
                .frame(width: size.width, height: size.height)
                .scaleEffect(0.95)
                .offset(y: 8)
                .opacity(0.5)

            card(front, verdict: verdict)
                .frame(width: size.width, height: size.height)
                .overlay { SwipeLoveBurst(isOn: isLoved, side: size.width * 0.42) }
                .scaleEffect(isPromoting ? 0.95 : press)
                .offset(x: drag.width, y: drag.height + (isPromoting ? 8 : 0))
                .rotationEffect(.degrees(Double(drag.width / 22)), anchor: .bottom)
                .opacity(isPromoting ? 0.5 : cardOpacity)
                .id(front.id)

            // La colonne du deck, posée à droite par-dessus la carte qui part.
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                SwipeAnswerColumn(
                    lit: answer,
                    rowWidth: 112,
                    rowHeight: min(32, size.height * 0.24),
                    spacing: min(46, size.height * 0.34),
                    fontSize: 12
                )
            }
            // Sur l'affiche, pas sur la plaque où se lit le titre.
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
            // Le schéma garde sa taille : c'est la légende qui suit le texte
            // agrandi.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .opacity(answer == nil ? 0 : 1)
            .animation(.easeOut(duration: 0.12), value: answer == nil)
        }
        .allowsHitTesting(false)
    }

    private func card(_ film: OnboardingFilm, verdict: (SwipeVerdict, Double)? = nil) -> some View {
        SwipeCardView(
            card: film.swipeCard,
            genre: film.genre,
            verdict: verdict?.0,
            verdictIntensity: verdict?.1 ?? 0,
            isArmed: isArmed
        )
    }

    /// Le tampon, tiré du déplacement comme sur Découvrir.
    private var verdict: (SwipeVerdict, Double)? {
        if -drag.height > abs(drag.width), -drag.height > 12 {
            return (.watchlist, min(1, Double(-drag.height / 60)))
        }
        guard abs(drag.width) > 8 else { return nil }
        return (drag.width > 0 ? .seen : .skipped, min(1, Double(abs(drag.width) / 56)))
    }

    /// La flèche et le mot, à gauche, quand la carte part de ce côté. Ils
    /// s'allument au rythme du geste et glissent d'un pas dans sa direction.
    private var skipCue: some View {
        let intensity = verdict.map { $0.0 == .skipped ? $0.1 : 0 } ?? 0

        return VStack(spacing: 7) {
            SwipeArrowGlyph(direction: .left, side: 24)
            Text(SwipeDirection.left.title)
                .planLabel()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(Ink.ink2)
        .frame(maxWidth: .infinity)
        .offset(x: reduceMotion ? 0 : -8 * intensity)
        .opacity(intensity)
    }

    // MARK: - La légende

    private var legend: some View {
        VStack(spacing: 0) {
            row(.seen, glyph: AnyView(SwipeArrowGlyph(direction: .right, side: 14)),
                what: String(localized: "Tu l'as vu", bundle: .app),
                how: String(localized: "Glisse à droite, puis monte ou descends", bundle: .app),
                // La légende suit la démonstration : elle nomme la réponse que
                // la colonne vient d'allumer.
                word: (answer ?? .seen).title)
            row(.watchlist, glyph: AnyView(SwipeArrowGlyph(direction: .up, side: 14)),
                what: String(localized: "Tu veux le voir", bundle: .app),
                how: String(localized: "Glisse vers le haut", bundle: .app),
                word: SwipeDirection.up.title)
            row(.skip, glyph: AnyView(SwipeArrowGlyph(direction: .left, side: 14)),
                what: String(localized: "Tu passes au suivant", bundle: .app),
                how: String(localized: "Glisse à gauche", bundle: .app),
                word: SwipeDirection.left.title)
            row(.love, glyph: AnyView(SwipeDoubleTapGlyph(side: 14)),
                what: String(localized: "Tu l'as adoré", bundle: .app),
                how: String(localized: "Touche deux fois l'affiche", bundle: .app),
                word: String(localized: "Coup de cœur", bundle: .app))
        }
        .overlay(alignment: .top) { Rectangle().fill(Ink.rule).frame(height: 1) }
    }

    private func row(_ gesture: Gesture, glyph: AnyView, what: String, how: String, word: String) -> some View {
        let isOn = active == gesture
        let accent = gesture == .love ? Color(hex: DoorArtifactKey.coeur.hue) : Ink.light

        return HStack(spacing: 0) {
            glyph
                .frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(what)
                    .planFont(14.5)
                    .foregroundStyle(isOn ? Ink.ink : Ink.ink2)
                Text(how)
                    .planFont(12)
                    .foregroundStyle(Ink.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(word)
                .planLabel()
                .lineLimit(1)
                .foregroundStyle(isOn ? accent : Ink.ink3)
        }
        .foregroundStyle(isOn ? Ink.ink : Ink.ink3)
        // La première consigne passe sur deux lignes : sans cette marge, elle
        // touchait les filets.
        .padding(.vertical, 6)
        .frame(minHeight: 46)
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.rule).frame(height: 1) }
        .animation(.easeOut(duration: 0.2), value: isOn)
        .accessibilityElement(children: .combine)
    }

    // MARK: - La démonstration

    private func play() async {
        try? await Task.sleep(for: .milliseconds(600))
        while !Task.isCancelled {
            for gesture in Gesture.allCases {
                guard !Task.isCancelled else { return }
                active = gesture
                await perform(gesture)
                guard !Task.isCancelled else { return }
                await nextCard()
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }

    private func perform(_ gesture: Gesture) async {
        if gesture == .love {
            // Deux battements, puis le cœur se pose : le double tap. Mouvement
            // réduit : le cœur se pose sans les battements.
            for _ in 0 ..< (reduceMotion ? 0 : 2) {
                withAnimation(.easeOut(duration: 0.08)) { press = 0.96 }
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { press = 1 }
                try? await Task.sleep(for: .milliseconds(110))
            }
            withAnimation(SwipeLoveBurst.pop) { isLoved = true }
            try? await Task.sleep(for: .milliseconds(800))
            await flyOut(to: CGSize(width: 420, height: 20))
            return
        }

        let target: CGSize = switch gesture {
        // Un pas assez long pour que la direction se lise avant le départ.
        case .seen: CGSize(width: 84, height: 4)
        case .skip: CGSize(width: -84, height: 4)
        default: CGSize(width: 0, height: -62)
        }

        if reduceMotion {
            // Le tampon se pose sans que la carte bouge.
            drag = target
            if gesture == .seen {
                await walkThroughAnswers()
            } else {
                try? await Task.sleep(for: .milliseconds(900))
            }
        } else {
            withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 0.7)) { drag = target }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(SwipeMotion.lock) { isArmed = true }
            if gesture == .seen {
                await walkThroughAnswers()
            } else {
                // Le temps de lire le mot allumé avant que la carte parte.
                try? await Task.sleep(for: .milliseconds(450))
            }
        }

        let away: CGSize = switch gesture {
        case .seen: CGSize(width: 420, height: 20)
        case .skip: CGSize(width: -420, height: 20)
        default: CGSize(width: 0, height: -640)
        }
        answer = nil
        await flyOut(to: away)
    }

    /// Les trois réponses l'une après l'autre. La carte accompagne à peine le
    /// doigt, comme sur Découvrir, et revient au milieu avant de partir.
    private func walkThroughAnswers() async {
        for (step, height) in [(SwipeAnswer.seen, 4.0), (.loved, -10), (.disliked, 16), (.seen, 4)] {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.24)) { drag.height = height }
                if answer != nil { try? await Task.sleep(for: .milliseconds(160)) }
            }
            guard !Task.isCancelled else { return }
            answer = step
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }
        }
    }

    /// La carte part du côté du geste, et s'efface en partant.
    private func flyOut(to away: CGSize) async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) { cardOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(180))
            return
        }
        withAnimation(.timingCurve(0.2, 0.7, 0.3, 1, duration: 0.28)) {
            drag = away
            cardOpacity = 0
        }
        try? await Task.sleep(for: .milliseconds(280))
    }

    /// La carte du dessous passe devant, et une nouvelle se glisse derrière.
    private func nextCard() async {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            index += 1
            drag = .zero
            isArmed = false
            isLoved = false
            answer = nil
            press = 1
            cardOpacity = 1
            isPromoting = true
        }
        // Une image pour que la nouvelle carte soit posée avant d'avancer.
        try? await Task.sleep(for: .milliseconds(16))
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.3)) {
            isPromoting = false
        }
    }
}
