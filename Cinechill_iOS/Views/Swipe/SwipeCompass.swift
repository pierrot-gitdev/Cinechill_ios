//
//  SwipeCompass.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les trois issues d'une carte, et celle que le geste est en train de choisir.
///
/// **Un seul objet pour toute la direction.** La carte en portait trois qui
/// disaient la même chose : un bandeau au bord, un tampon dans un coin, et ces
/// repères-ci. Trois écritures, deux vocabulaires, et un écran chargé au moment
/// précis où il faut décider vite. Ils sont réunis ici : le repère de la
/// direction engagée prend la teinte du verdict et s'enclenche au seuil, les
/// deux autres s'effacent. À droite, il s'efface aussi : la colonne des trois
/// réponses (`SwipeAnswerColumn`) prend sa place. Le liseré de la carte reste, parce qu'il est d'un autre registre :
/// c'est la carte qui réagit, pas une quatrième étiquette.
///
/// Elle n'apparaît qu'au contact ou à l'arrivée sur l'écran, jamais en
/// permanence : la planche des gestes s'ouvre une fois dans une vie et
/// l'onboarding aussi, restait le trou entre les deux. Elle ne
/// demande aucun geste et part toute seule. Passé les premières cartes, seul
/// le repère de la direction engagée reste : voir `SwipeDeckView.cardsAnswered`.
struct SwipeCompass: View {
    /// Le verdict que le geste en cours désigne, s'il y en a un.
    var engaged: SwipeVerdict?
    /// Avancement du geste vers son seuil, de 0 à 1.
    var intensity: Double = 0
    /// Le seuil est franchi : le verdict est acquis si le doigt se lève.
    var isArmed = false
    /// Les quatre repères, ou seulement celui que le geste désigne.
    var showsAll = true

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            marker(.up)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // Le quatrième geste n'a pas de direction : il se pose sous la
            // ligne des deux autres, au milieu de l'affiche, et s'efface dès
            // que la carte part d'un côté. Centré, il chevauchait les repères
            // des côtés sur toute carte de moins de 350 pt de large.
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    marker(.left)
                    Spacer(minLength: 0)
                    marker(.right)
                }
                .alignmentGuide(.compassAxis) { $0[VerticalAlignment.center] }
                // En texte agrandi, la plaque du titre monte jusqu'au milieu de
                // la carte : le double appui se poserait dessus. La planche
                // du « ? » le montre.
                if !typeSize.isAccessibilitySize { loveMarker }
            }
            // La ligne des côtés reste au milieu de la carte, quelle que soit
            // la taille du texte : c'est elle qu'on aligne, pas la pile.
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: Alignment(horizontal: .center, vertical: .compassAxis)
            )
        }
        .padding(16)
        // Agrandis au maximum, les repères couvraient le titre du film.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // Purement indicative : la carte porte déjà son indice d'accessibilité,
        // qui énonce les trois gestes.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// La flèche est toujours du côté où le doigt doit partir : à gauche du mot
    /// pour un geste vers la gauche, à droite pour un geste vers la droite,
    /// au-dessus pour un geste vers le haut. C'est la position, avant la
    /// pointe, qui dit la direction.
    @ViewBuilder
    private func marker(_ direction: SwipeDirection) -> some View {
        let isEngaged = engaged == direction.verdict
        let glyph = SwipeArrowGlyph(direction: direction.arrow, side: 12)
        let word = Text(direction.title).planLabel()

        Group {
            switch direction {
            case .up:
                VStack(spacing: 5) { glyph; word }
            case .left:
                HStack(spacing: 7) { glyph; word }
            case .right:
                HStack(spacing: 7) { word; glyph }
            }
        }
        .foregroundStyle(isEngaged ? direction.verdict.tint : direction.titleTint)
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            Ink.ground.opacity(isEngaged ? 0.92 : 0.82),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(borderTint(isEngaged: isEngaged, of: direction), lineWidth: 1)
        )
        // Le repère retenu grossit d'un cran au seuil : le doigt sent le déclic
        // en même temps que la vibration.
        .scaleEffect(isEngaged && isArmed ? 1.06 : 1)
        .animation(SwipeMotion.lock, value: isArmed)
        .opacity(presence(isEngaged: isEngaged && direction != .right))
    }

    private var loveMarker: some View {
        VStack(spacing: 6) {
            SwipeDoubleTapGlyph(side: 14)
            Text("Coup de cœur", bundle: .app).planLabel()
            // « Deux touches » se lisait comme des touches de clavier : la
            // consigne reprend le verbe de la planche des gestes.
            Text("Touche deux fois", bundle: .app)
                .planFont(11)
                .foregroundStyle(Ink.ink2)
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Ink.ground.opacity(0.82), in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.rule, lineWidth: 1)
        )
        .opacity(!showsAll ? 0 : engaged == nil ? 1 : max(0, 1 - intensity / 0.25))
    }

    private func borderTint(isEngaged: Bool, of direction: SwipeDirection) -> Color {
        guard isEngaged else { return Ink.rule }
        return direction.verdict.tint.opacity(isArmed ? 1 : 0.35 + 0.5 * intensity)
    }

    /// Les deux issues qu'on ne choisit pas s'effacent vite : passé le tiers du
    /// parcours, il ne reste que celle qu'on tient.
    private func presence(isEngaged: Bool) -> Double {
        if isEngaged { return 1 }
        guard showsAll else { return 0 }
        return engaged == nil ? 1 : max(0, 1 - intensity / 0.4)
    }
}

private extension VerticalAlignment {
    /// La ligne des repères « Passer » et « J'ai vu » : le milieu de la
    /// carte, sur lequel le repère du coup de cœur se cale par en dessous.
    nonisolated enum CompassAxis: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[VerticalAlignment.center]
        }
    }

    nonisolated static let compassAxis = VerticalAlignment(CompassAxis.self)
}

/// Le rappel du coup de cœur, posé sur l'affiche : une plaque de la boussole,
/// en plus grand, avec ce qu'on gagne à toucher deux fois. Il ne prend aucun
/// toucher : le double tap qu'il réclame passe à travers lui.
struct SwipeLoveHint: View {
    /// La question s'accorde : on demande « adorée » pour une série.
    var isSeries = false

    var body: some View {
        HStack(spacing: 14) {
            SwipeDoubleTapGlyph(side: 26)
                .foregroundStyle(Ink.ink)
            VStack(alignment: .leading, spacing: 3) {
                Text(isSeries ? String(localized: "Tu l'as adorée ?", bundle: .app)
                              : String(localized: "Tu l'as adoré ?", bundle: .app))
                    .planFont(14.5, weight: .medium)
                    .foregroundStyle(Ink.ink)
                Text("Touche deux fois l'affiche.", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Ink.ground.opacity(0.94), in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, lineWidth: 1)
        )
        .allowsHitTesting(false)
        // La carte porte déjà l'indice VoiceOver et l'action « J'ai adoré ».
        .accessibilityHidden(true)
    }
}

// MARK: - Les trois réponses

/// « J'ai adoré », « J'ai vu », « Pas aimé », en colonne pendant que la carte
/// part à droite. On monte, on descend ou on file tout droit, et on relâche.
///
/// Elle est posée sur l'écran et non sur la carte : des cibles qui glissent et
/// s'inclinent avec la carte ne se visent pas. La réponse allumée prend l'aplat
/// clair des actions principales, texte sombre ; c'est elle, et elle seule, qui
/// part quand le doigt se lève.
struct SwipeAnswerColumn: View {
    /// La réponse désignée, `nil` tant que relâcher ne ferait rien.
    var lit: SwipeAnswer?
    var rowWidth: CGFloat
    var rowHeight: CGFloat
    /// De centre à centre.
    var spacing: CGFloat
    var fontSize: CGFloat = 17

    var body: some View {
        VStack(spacing: spacing - rowHeight) {
            ForEach(SwipeAnswer.allCases, id: \.self) { answer in
                row(answer)
            }
        }
        .allowsHitTesting(false)
        // VoiceOver a ses propres actions sur la carte.
        .accessibilityHidden(true)
    }

    private func row(_ answer: SwipeAnswer) -> some View {
        let isLit = lit == answer
        return Text(answer.title)
            .planFont(fontSize, weight: .semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isLit ? Ink.ground : Ink.ink2)
            // Le texte part de la gauche : le doigt arrive par la droite.
            .padding(.horizontal, rowHeight * 0.28)
            .frame(width: rowWidth, height: rowHeight, alignment: .leading)
            .background(
                isLit ? Ink.paper : Ink.ground.opacity(0.94),
                in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(isLit ? Color.clear : Ink.ruleSet, lineWidth: 1)
            )
            // Une valeur qui change, rien ne se déplace : le même retour avec
            // ou sans mouvement réduit.
            .animation(.easeOut(duration: 0.1), value: isLit)
    }
}

#Preview("Les trois réponses") {
    ZStack {
        Ink.ground2.ignoresSafeArea()
        SwipeAnswerColumn(lit: .loved, rowWidth: 184, rowHeight: 64, spacing: 112)
    }
}

#Preview("La boussole") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        HStack(spacing: 20) {
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .fill(Ink.ground2)
                .overlay(SwipeCompass())
                .frame(width: 250, height: 400)

            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .fill(Ink.ground2)
                .overlay(SwipeCompass(engaged: .seen, intensity: 1, isArmed: true))
                .frame(width: 250, height: 400)
        }
    }
}
