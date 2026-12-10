//
//  ShareViewController.swift
//  CinechillShare
//

import SwiftUI
import UIKit

/// Le point d'entrée de l'extension, déclaré dans `Info.plist`
/// (`NSExtensionPrincipalClass`). Il ne fait qu'héberger la vue SwiftUI.
final class ShareViewController: UIViewController {
    private var model: ShareModel?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(ShareInk.ground)
        overrideUserInterfaceStyle = .dark

        ShareSession.configure()
        let model = ShareModel(context: extensionContext)
        self.model = model

        let host = UIHostingController(rootView: ShareView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        model.start()
    }
}
