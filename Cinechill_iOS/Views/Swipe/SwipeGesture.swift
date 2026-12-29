//
//  SwipeGesture.swift
//  Cinechill_iOS
//

import CoreGraphics
import Foundation

/// Ce qu'on dit d'un film qu'on a vu, dans l'ordre de la colonne.
///
/// Ce n'est pas une quatrième direction : c'est l'avis que porte un « vu ».
/// `seen` est la réponse neutre, celle du geste tout droit.
nonisolated enum SwipeAnswer: CaseIterable, Hashable, Sendable {
    case loved, seen, disliked
}

/// Le geste du deck : où va la carte, et quelle réponse le doigt désigne.
///
/// Une valeur pure. Elle reçoit des positions et des instants, rend un état, et
/// ne connaît ni SwiftUI ni l'horloge : c'est ce qui permet de la rejouer hors
/// de l'app avec de vraies trajectoires de pouce.
///
/// **Le verrou.** Trente points vers la droite, plus que la hauteur parcourue,
/// et le geste reste « à droite » jusqu'à ce que le doigt revienne près du
/// centre. Monter vers « J'ai adoré » ne bascule donc jamais vers « À voir ».
/// La hauteur se mesure depuis le point de verrouillage.
///
/// **La zone neutre** fait ±96 pt. Un pouce ne trace pas une droite : en
/// poussant une carte, il monte ou descend d'une cinquantaine de points, et
/// à ±70 pt, la valeur d'avant, « J'ai vu » se perdait trop souvent au profit
/// d'une voisine. Le retour se fait à 78 pt : dix-huit points d'écart, pour
/// qu'un doigt qui tremble à la frontière n'allume pas les deux réponses tour
/// à tour.
///
/// **Un avis se pose, il ne s'attrape pas au passage.** Une réponse autre que
/// « J'ai vu » ne s'allume que si le doigt y est venu en montant ou en
/// descendant franchement, puis ralentit (350 pt/s) ou y reste 120 ms. Un
/// balayage lancé la traverse trop vite. Un pouce gauche, qui descend en
/// arrondi tout en poussant la carte, y arrive en biais : il lui faut 250 ms
/// sur place. Et ce qui part est ce qui est allumé, jamais autre chose : un
/// faux coup de cœur fausse les propositions, un coup de cœur manqué se
/// rattrape.
nonisolated struct SwipeGestureTracker: Equatable {
    /// La place entre le point de toucher et les bords de l'écran.
    struct Room: Equatable {
        var right: CGFloat
        var up: CGFloat
        var down: CGFloat
    }

    enum Direction: Equatable { case left, up, right }

    enum Outcome: Equatable {
        case left, up
        case right(SwipeAnswer)
    }

    /// La distance qui décide, à gauche et en haut.
    static let sideDistance: CGFloat = 105
    static let upDistance: CGFloat = 130
    /// Moins qu'à gauche : il reste une réponse à choisir, et le pouce a besoin
    /// de place à sa droite pour le faire.
    static let rightDistance: CGFloat = 84
    /// Un doigt posé près du bord droit n'a pas 84 pt devant lui.
    static let rightDistanceMinimum: CGFloat = 40

    static let lockDistance: CGFloat = 30
    static let unlockDistance: CGFloat = 16
    /// Une carte engagée à droite le reste jusque-là : en montant ou en
    /// descendant, le pouce revient vers la paume de trente à quarante points.
    static let holdDistance: CGFloat = 44

    static let answerEnter: CGFloat = 96
    static let answerExit: CGFloat = 78
    /// Ce que le doigt doit garder devant lui pour atteindre une réponse.
    static let answerRoom: CGFloat = answerEnter + 14
    /// Le recalage du point de départ, au plus, près d'un bord de l'écran.
    static let referenceShift: CGFloat = 36

    static let restingSpeed: CGFloat = 350
    static let restingTime: TimeInterval = 0.12
    /// Le temps de pose d'un doigt arrivé en biais.
    static let slantedRestingTime: TimeInterval = 0.25
    /// La pente à partir de laquelle un mouvement vise une réponse.
    static let aimingSlope: CGFloat = 2
    private static let speedWindow: TimeInterval = 0.06

    private struct Sample: Equatable {
        let x: CGFloat
        let y: CGFloat
        let time: TimeInterval
    }

    let room: Room
    /// La distance qui engage la carte à droite, pour ce toucher-ci.
    let rightReach: CGFloat

    private(set) var translation: CGSize = .zero
    private(set) var isLocked = false
    private(set) var isArmed = false
    /// La réponse allumée. Neutre tant que rien d'autre n'a été posé.
    private(set) var answer: SwipeAnswer = .seen
    /// Part de la hauteur du doigt que suit la carte. Elle baisse une fois la
    /// carte à droite : la hauteur sert alors à choisir, et une carte qui
    /// monterait avec le doigt passerait son titre sous la colonne.
    private(set) var verticalFollow: CGFloat = 1
    /// La hauteur du doigt au verrouillage.
    private(set) var lockHeight: CGFloat = 0

    /// Un geste qui a déjà été verrouillé ne peut plus finir en « À voir » :
    /// revenir au centre depuis « J'ai adoré » laisse le doigt cent points plus
    /// haut, et annuler aurait rangé le film en watchlist.
    private var hasLocked = false
    private var reference: CGFloat = 0
    private var zone: SwipeAnswer = .seen
    private var zoneSince: TimeInterval = 0
    /// Le doigt est venu sur cette réponse en montant ou en descendant, pas en
    /// poussant la carte.
    private var isAimed = false
    private var samples: [Sample] = []

    init(room: Room) {
        self.room = room
        rightReach = min(Self.rightDistance, max(Self.rightDistanceMinimum, room.right))
    }

    // MARK: - Ce que l'écran lit

    /// La direction engagée, et son avancement vers le seuil, de 0 à 1.
    var engaged: (direction: Direction, progress: CGFloat)? {
        let x = translation.width
        let up = -translation.height
        if !hasLocked, up > abs(x), up > 18 {
            return (.up, min(1, up / Self.upDistance))
        }
        guard abs(x) > 12 else { return nil }
        // Engagée à droite, la carte le reste jusqu'au seuil de maintien : la
        // pile ne recule pas pendant qu'on choisit.
        if isLocked, isArmed { return (.right, 1) }
        return x > 0
            ? (.right, min(1, x / rightReach))
            : (.left, min(1, -x / Self.sideDistance))
    }

    /// La réponse à montrer allumée, `nil` tant que lever le doigt n'enverrait
    /// rien.
    var litAnswer: SwipeAnswer? { isLocked && isArmed ? answer : nil }

    /// Le doigt est sur une réponse qui n'est pas encore allumée : il faut
    /// revenir voir, un doigt immobile n'envoie plus d'événement.
    var needsSettling: Bool { isLocked && isArmed && zone != answer }

    // MARK: - Le geste

    mutating func update(to new: CGSize, at time: TimeInterval) {
        let previous = translation
        translation = new
        samples.append(Sample(x: new.width, y: new.height, time: time))
        if let first = samples.lastIndex(where: { $0.time <= time - Self.speedWindow }), first > 0 {
            samples.removeFirst(first)
        }

        if isLocked, new.width < Self.unlockDistance {
            isLocked = false
            isArmed = false
            answer = .seen
            zone = .seen
        } else if !isLocked, new.width >= Self.lockDistance,
                  hasLocked || new.width > abs(new.height) {
            lock(from: previous, to: new, at: time)
        }

        if isLocked {
            let travel = (new.width - Self.lockDistance) / (rightReach - Self.lockDistance)
            verticalFollow = min(verticalFollow, 1 - 0.8 * min(1, max(0, travel)))
            updateZone(at: time)
        }
        updateArming(at: time)
        settle(at: time)
    }

    /// Allume la réponse sous le doigt s'il s'y est posé. Appelée à chaque
    /// position, et par l'écran quand le doigt ne bouge plus.
    mutating func settle(at time: TimeInterval) {
        guard isLocked, isArmed, zone != .seen else {
            answer = .seen
            return
        }
        guard zone != answer else { return }
        let rested = time - zoneSince
        let isPosed = isAimed
            ? speed(at: time) <= Self.restingSpeed || rested >= Self.restingTime
            : rested >= Self.slantedRestingTime
        answer = isPosed ? zone : .seen
    }

    /// Le doigt se lève. `predicted` est la course projetée par iOS : c'est elle
    /// qui valide un lancer court, et qui rappelle une carte relancée vers le
    /// centre. Elle ne choisit jamais la réponse.
    mutating func release(at new: CGSize, predicted: CGSize, time: TimeInterval) -> Outcome? {
        let shown = answer
        let wasArmed = isArmed
        update(to: new, at: time)
        // Rien ne s'allume au lever du doigt : personne ne l'aurait vu.
        let final = answer == shown ? shown : .seen

        if isLocked, isArmed {
            let pullsBack = new.width - predicted.width
            let isThrownBack = predicted.width <= Self.unlockDistance
                && pullsBack > abs(predicted.height - new.height)
            return isThrownBack ? nil : .right(final)
        }

        // Une carte armée ne se désarme qu'à 90 % du seuil.
        let slack: CGFloat = wasArmed ? 0.9 : 1
        let up = -predicted.height
        if !hasLocked, up > Self.upDistance * slack, abs(predicted.width) < up * 0.8, -new.height > 12 {
            return .up
        }
        if new.width > 12, predicted.width > rightReach {
            return .right(.seen)
        }
        if new.width < -12, -predicted.width > Self.sideDistance * slack {
            return .left
        }
        return nil
    }

    // MARK: - Le détail

    private mutating func lock(from previous: CGSize, to new: CGSize, at time: TimeInterval) {
        isLocked = true
        hasLocked = true
        // Un geste rapide saute par-dessus les trente points : la hauteur est
        // celle du passage, pas celle de la première position reçue après.
        var height = new.height
        if previous.width < Self.lockDistance, new.width > previous.width {
            let part = (Self.lockDistance - previous.width) / (new.width - previous.width)
            height = previous.height + (new.height - previous.height) * part
        }
        lockHeight = height
        // Le doigt parti du bas de l'écran n'a pas toujours 110 pt sous lui : on
        // remonte alors le point de départ de ce qui manque.
        let missingBelow = Self.answerRoom - (room.down - height)
        let missingAbove = Self.answerRoom - (room.up + height)
        reference = height
            - min(Self.referenceShift, max(0, missingBelow))
            + min(Self.referenceShift, max(0, missingAbove))
        zone = .seen
        zoneSince = time
    }

    private mutating func updateZone(at time: TimeInterval) {
        let height = translation.height - reference
        let next: SwipeAnswer
        if height <= -(zone == .loved ? Self.answerExit : Self.answerEnter) {
            next = .loved
        } else if height >= (zone == .disliked ? Self.answerExit : Self.answerEnter) {
            next = .disliked
        } else {
            next = .seen
        }
        if next != zone {
            zone = next
            zoneSince = time
            isAimed = false
        }
        if zone != .seen, !isAimed, let first = samples.first {
            let rise = abs(translation.height - first.y)
            isAimed = rise >= 6 && rise >= Self.aimingSlope * abs(translation.width - first.x)
        }
    }

    private mutating func updateArming(at time: TimeInterval) {
        let armed: Bool
        if isLocked {
            armed = translation.width >= (isArmed ? min(Self.holdDistance, rightReach - 12) : rightReach)
            // Le temps de pose ne commence qu'une fois la carte engagée.
            if armed, !isArmed { zoneSince = time }
        } else {
            let progress = engaged?.progress ?? 0
            armed = progress >= (isArmed ? 0.9 : 1)
        }
        isArmed = armed
    }

    /// La vitesse du doigt sur les soixante dernières millisecondes, en points
    /// par seconde. Elle tombe à zéro d'elle-même quand plus rien n'arrive.
    private func speed(at time: TimeInterval) -> CGFloat {
        guard let last = samples.last else { return 0 }
        let start = samples.last { $0.time <= time - Self.speedWindow } ?? samples[0]
        let elapsed = time - start.time
        guard elapsed > 0 else { return .infinity }
        return hypot(last.x - start.x, last.y - start.y) / CGFloat(elapsed)
    }
}

/// La place des trois réponses sur la carte.
///
/// La colonne se centre sur le doigt, puis se cale dans l'affiche : elle ne
/// descend pas sur la plaque, où se lit le titre. Elle ne bouge plus ensuite.
/// Le choix, lui, se fait sur la course du doigt, toujours la même : sur une
/// petite carte les réponses se resserrent à l'écran, pas sous le pouce.
nonisolated struct SwipeAnswerLayout: Equatable {
    /// La distance entre deux réponses, de centre à centre.
    let spacing: CGFloat
    let rowHeight: CGFloat
    let rowWidth: CGFloat
    /// Le milieu de la colonne, dans le repère de la carte.
    let centerX: CGFloat
    let centerY: CGFloat

    private static let inset: CGFloat = 8
    private static let widestSpacing: CGFloat = 140
    private static let wantedSpacing: CGFloat = 116

    /// - Parameters:
    ///   - touchY: la hauteur du doigt au verrouillage, dans la carte.
    ///   - plateHeight: la plaque de légende, synopsis fermé.
    init(card: CGSize, plateHeight: CGFloat, touchY: CGFloat) {
        let top = Self.inset
        let bottom = card.height - plateHeight - Self.inset
        let available = max(0, bottom - top)

        // 64 pt de haut quand la carte le permet. Sinon la hauteur cède avant
        // l'écart : c'est l'écart qui évite de se tromper.
        var height = min(64, max(56, available - 2 * Self.wantedSpacing))
        if available < 3 * height + 2 * Self.inset { height = 44 }
        rowHeight = height
        spacing = min(Self.widestSpacing, max(height + Self.inset, (available - height) / 2))

        let reach = spacing + height / 2
        centerY = max(top + reach, min(touchY, bottom - reach))
        rowWidth = min(184, card.width * 0.64)
        centerX = card.width - 12 - rowWidth / 2
    }
}
