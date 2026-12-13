//
//  WatchlistKeepButton.swift
//  Cinechill_iOS
//

import SwiftUI

/// « Garder 90 jours de plus », sur la carte du soir et sur la fiche.
///
/// Un lien souligné, pas un bouton plein : l'action principale de ces deux
/// écrans reste de regarder le film. Pendant l'écriture le faisceau prend sa
/// place, et l'échéance affichée ne bouge qu'une fois Firestore revenu.
struct WatchlistKeepButton: View {
    let entry: WatchlistEntry

    @EnvironmentObject private var libraryStore: LibraryStore

    var body: some View {
        if libraryStore.isRenewing(entry) {
            CinechillSpinner(size: 13)
                .frame(minHeight: 28)
                .accessibilityLabel(String(localized: "Enregistrement…", bundle: .app))
        } else {
            Button {
                libraryStore.renewWatchlistEntry(entry)
            } label: {
                Text("Garder 90 jours de plus", bundle: .app)
                    .planFont(13, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .multilineTextAlignment(.leading)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                    }
                    .frame(minHeight: 28)
                    // 44 pt de cible autour d'un lien de 13 pt.
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
        }
    }
}
