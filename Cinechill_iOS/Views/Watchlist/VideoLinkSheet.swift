//
//  VideoLinkSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// Ajouter un film depuis le lien d'une vidéo TikTok, dans l'app.
///
/// Le même écran que le bouton Partager de TikTok (`ShareView`, le cadre
/// vide devant le mur d'affiches), pour qui a copié le lien plutôt que
/// partagé la vidéo. Dans l'app, le mur porte les affiches de la
/// bibliothèque de l'utilisateur.
struct VideoLinkSheet: View {
    /// Le texte déjà collé depuis le bandeau de la liste : la recherche part
    /// tout de suite. Sans lui, le cadre attend un lien.
    let pastedText: String?
    let wallPosters: [URL]

    @Environment(\.dismiss) private var dismiss
    @State private var model: ShareModel?

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()
            if let model {
                ShareView(model: model, wallPosters: wallPosters)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard model == nil else { return }
            let model = ShareModel { dismiss() }
            self.model = model
            if let pastedText { model.paste(pastedText) }
        }
    }
}

/// Une ouverture de la feuille, avec ou sans texte déjà collé.
struct VideoLinkRequest: Identifiable {
    let id = UUID()
    let pastedText: String?
}
