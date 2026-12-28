//
//  TabBarFold.swift
//  Cinechill_iOS
//

import Observation
import SwiftUI

/// Le repli de la barre d'onglets : quand on descend dans une page, elle se
/// réduit à l'onglet ouvert, à gauche, et laisse voir les affiches. Elle revient
/// entière dès qu'on remonte, en haut de la page, ou quand on la touche.
///
/// Les mêmes seuils que la barre de Footbar.
@MainActor
@Observable
final class TabBarFold {
    /// Où en est une page qui défile.
    struct Position {
        /// 0 en haut de la page ; négatif quand on tire pour rafraîchir.
        var offset: CGFloat
        /// La course entière de la page ; négative quand tout tient à l'écran.
        var range: CGFloat
        /// La marge du haut : l'indicateur de rafraîchissement l'agrandit, puis la rend.
        var inset: CGFloat = 0
    }

    /// D'où vient le mouvement.
    enum Source {
        case finger
        /// L'élan, une fois le doigt levé.
        case momentum
        /// La page s'est déplacée seule : contenu qui grandit, retour en haut.
        case page
    }

    /// Une page trop courte ne replie rien.
    private static let minRange: CGFloat = 120
    /// Le chemin à parcourir d'affilée dans un sens.
    private static let threshold: CGFloat = 24
    /// Rien ne se replie sur les premiers points d'une page.
    private static let start: CGFloat = 48
    /// À moins de 8 pt du haut, la barre est entière.
    private static let top: CGFloat = 8

    private(set) var isFolded = false

    @ObservationIgnored private var last: Position?
    @ObservationIgnored private var travel: CGFloat = 0
    /// Barre rouverte pendant que la page file encore : l'élan ne la replie
    /// pas, il faut un nouveau geste.
    @ObservationIgnored private var waitsForFinger = false

    /// Une page arrive à l'écran : sa position de départ n'est pas un mouvement.
    func pageAppeared() {
        last = nil
        travel = 0
    }

    /// Un onglet, un écran empilé, un appui sur la barre repliée.
    func unfold() {
        waitsForFinger = true
        set(false)
    }

    func scrolled(_ position: Position, by source: Source) {
        if source == .finger { waitsForFinger = false }
        defer { last = position }
        guard let last else { return }

        // Bornée : le rebond en haut ou en bas de la page ne bouge pas la barre.
        func bounded(_ y: CGFloat) -> CGFloat { min(max(y, 0), max(position.range, 0)) }
        let offset = bounded(position.offset)
        guard position.range >= Self.minRange, offset > Self.top else {
            // La page a pu changer de taille pendant une mise à jour de SwiftUI.
            if source == .page { DispatchQueue.main.async { self.set(false) } } else { set(false) }
            return
        }
        guard source != .page, position.inset == last.inset else { return }

        let delta = offset - bounded(last.offset)
        guard delta != 0 else { return }
        if (delta > 0) != (travel > 0) { travel = 0 }
        travel += delta
        if travel > Self.threshold, offset > Self.start, !waitsForFinger {
            set(true)
        } else if travel < -Self.threshold {
            set(false)
        }
    }

    private func set(_ folded: Bool) {
        travel = 0
        if isFolded != folded { isFolded = folded }
    }
}

extension EnvironmentValues {
    /// Le repli de la barre, posé par `MainTabView`.
    @Entry var tabBarFold: TabBarFold?
}

extension View {
    /// À poser sur le **contenu** d'un `ScrollView` vertical : descendre dans
    /// cette page replie la barre d'onglets. Sans effet dans une feuille ou un
    /// plein écran, qui recouvrent la barre.
    ///
    /// Les fiches n'en ont pas besoin : leurs boutons sont posés sur la barre,
    /// la réduire ne montrerait rien de plus.
    func foldsTabBar() -> some View {
        background(alignment: .top) {
            TabBarFoldProbe().frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }
}

/// Un contrôleur vide dans la page. Il lit le défilement d'UIKit, qui dit aussi
/// si c'est le doigt qui le mène, et il apprend dès le début d'une transition
/// que la page s'en va.
private struct TabBarFoldProbe: UIViewControllerRepresentable {
    @Environment(\.tabBarFold) private var fold

    func makeUIViewController(context: Context) -> TabBarFoldProbeController {
        let controller = TabBarFoldProbeController()
        controller.fold = fold
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: TabBarFoldProbeController, context: Context) {
        controller.fold = fold
    }
}

private final class TabBarFoldProbeController: UIViewController {
    var fold: TabBarFold?
    private var observation: NSKeyValueObservation?

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // Présentée par-dessus les onglets, la page ne voit pas la barre.
        guard let fold, presentingViewController == nil, let page = enclosingScrollView else { return }
        fold.pageAppeared()
        observation = page.observe(\.contentOffset) { [weak self] page, _ in
            MainActor.assumeIsolated { self?.read(page) }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard observation != nil else { return }
        observation = nil
        fold?.unfold()
    }

    private var enclosingScrollView: UIScrollView? {
        var view = view.superview
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }

    private func read(_ page: UIScrollView) {
        let insets = page.adjustedContentInset
        let source: TabBarFold.Source = if page.isDecelerating {
            .momentum
        } else if page.isTracking || page.isDragging {
            .finger
        } else {
            .page
        }
        fold?.scrolled(
            .init(
                offset: page.contentOffset.y + insets.top,
                range: page.contentSize.height + insets.top + insets.bottom - page.bounds.height,
                inset: insets.top
            ),
            by: source
        )
    }
}
