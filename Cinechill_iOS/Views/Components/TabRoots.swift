//
//  TabRoots.swift
//  Cinechill_iOS
//

import SwiftUI

/// Ramène un onglet à son écran principal.
///
/// Les écrans s'empilent par cinq voies différentes (liens par valeur, par
/// destination, `isPresented`, `item`), qu'aucun `NavigationPath` ne voit
/// toutes. Le contrôleur d'UIKit, lui, les connaît toutes : `popToRoot` est le
/// geste de l'appui long sur le bouton retour d'iOS, et SwiftUI remet à jour
/// les liaisons de chaque écran qu'il referme.
@MainActor
final class TabRoots {
    private struct Weak { weak var controller: UIViewController? }
    private var anchors: [Int: Weak] = [:]

    fileprivate func register(_ controller: UIViewController, tab: Int) {
        anchors[tab] = Weak(controller: controller)
    }

    /// Referme tout ce qui est empilé dans l'onglet. Animé seulement quand on
    /// regarde cet onglet : en arrivant d'un autre, on arrive sur la racine.
    func returnToRoot(of tab: Int, animated: Bool) {
        guard let navigation = anchors[tab]?.controller?.navigationController,
              navigation.viewControllers.count > 1 else { return }
        navigation.view.endEditing(true)
        navigation.popToRootViewController(animated: animated)
    }
}

extension EnvironmentValues {
    @Entry var tabRoots: TabRoots?
    /// Le rang de l'onglet qui porte cette vue, posé par `MainTabView`.
    @Entry var tabIndex: Int?
    /// La hauteur que la barre d'onglets recouvre au-dessus de la zone sûre.
    @Entry var tabBarClearance: CGFloat = 0
}

extension View {
    /// À poser sur l'écran racine d'un onglet, **dans** sa `NavigationStack`.
    /// Il réserve aussi la place de la barre dans toute la pile.
    func tabRoot() -> some View {
        background { TabRootAnchor().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Un contrôleur vide, présent dans l'écran racine : il donne accès à la pile
/// qui le contient.
///
/// La place de la barre se réserve ici, sur le contrôleur de navigation, et non
/// par un `safeAreaInset` autour de la `NavigationStack` : la zone sûre d'UIKit
/// descend dans chaque écran empilé, sans qu'aucun ait à s'en occuper. Les
/// feuilles et les pleins écrans, présentés hors de la pile, ne la reçoivent
/// pas : ils recouvrent la barre.
private struct TabRootAnchor: UIViewControllerRepresentable {
    @Environment(\.tabRoots) private var roots
    @Environment(\.tabIndex) private var tab
    @Environment(\.tabBarClearance) private var clearance

    func makeUIViewController(context: Context) -> TabRootAnchorController {
        let controller = TabRootAnchorController()
        controller.clearance = clearance
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        register(controller)
        return controller
    }

    func updateUIViewController(_ controller: TabRootAnchorController, context: Context) {
        controller.clearance = clearance
        register(controller)
    }

    private func register(_ controller: UIViewController) {
        guard let roots, let tab else { return }
        roots.register(controller, tab: tab)
    }
}

private final class TabRootAnchorController: UIViewController {
    var clearance: CGFloat = 0 {
        didSet { reserveTabBar() }
    }

    // La pile n'est connue qu'une fois le contrôleur en place : à sa création,
    // `navigationController` est encore nul.
    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        reserveTabBar()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        reserveTabBar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        reserveTabBar()
    }

    private func reserveTabBar() {
        guard let navigationController,
              navigationController.additionalSafeAreaInsets.bottom != clearance else { return }
        navigationController.additionalSafeAreaInsets.bottom = clearance
    }
}
