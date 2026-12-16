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
}

extension View {
    /// À poser sur l'écran racine d'un onglet, **dans** sa `NavigationStack`.
    func tabRoot() -> some View {
        background { TabRootAnchor().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Un contrôleur vide, présent dans l'écran racine : il donne accès à la pile
/// qui le contient.
private struct TabRootAnchor: UIViewControllerRepresentable {
    @Environment(\.tabRoots) private var roots
    @Environment(\.tabIndex) private var tab

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        register(controller)
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        register(controller)
    }

    private func register(_ controller: UIViewController) {
        guard let roots, let tab else { return }
        roots.register(controller, tab: tab)
    }
}
