//
//  WatchlistAddSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les trois façons d'ajouter un film, derrière le « + ».
struct WatchlistAddSheet: View {
    enum Source { case search, discover, tiktok }

    let onChoose: (Source) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LibraryFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                LibrarySheetTitle(String(localized: "Ajouter un film", bundle: .app))
                    .padding(.bottom, 8)
                row(.search, "magnifyingglass",
                    String(localized: "Le chercher", bundle: .app),
                    String(localized: "Par son titre, son genre ou son année", bundle: .app))
                row(.discover, "rectangle.stack",
                    String(localized: "Aller dans Découvrir", bundle: .app),
                    String(localized: "Fais glisser un film vers le haut pour le garder", bundle: .app))
                row(.tiktok, "link",
                    String(localized: "Depuis TikTok", bundle: .app),
                    String(localized: "Colle le lien d'une vidéo, on trouve le film", bundle: .app))
            }
        } footer: {
            EmptyView()
        }
    }

    private func row(_ source: Source, _ icon: String, _ title: String, _ detail: String) -> some View {
        Button {
            dismiss()
            onChoose(source)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .regular)) // une icône d'outil garde sa taille
                    .foregroundStyle(Ink.ink2)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .planFont(15)
                        .foregroundStyle(Ink.ink)
                    Text(detail)
                        .planFont(12)
                        .foregroundStyle(Ink.ink2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            .overlay(alignment: .bottom) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .accessibilityElement(children: .combine)
    }
}
