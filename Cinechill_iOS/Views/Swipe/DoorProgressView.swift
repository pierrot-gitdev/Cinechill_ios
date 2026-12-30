//
//  DoorProgressView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Où en est la Porte, vu depuis Découvrir : les étapes, leurs comptes, et
/// celle qu'on peut faire tout de suite.
///
/// Les comptes viennent de la bibliothèque du téléphone quand elle est en
/// avance sur la dernière mesure du serveur, carte en main comprise.
nonisolated struct DoorProgress: Equatable {
    struct Step: Equatable, Identifiable {
        let key: DoorArtifactKey
        let current: Int
        let target: Int
        let isDone: Bool

        var id: DoorArtifactKey { key }
        var shownCurrent: Int { isDone ? target : min(current, target) }
        var fraction: Double {
            if isDone { return 1 }
            return target > 0 ? min(1, Double(current) / Double(target)) : 0
        }
        /// Les étapes de goût se font sur une planche, sans balayer.
        var isTaste: Bool { key == .coeur || key == .deceptions }
    }

    let series: Bool
    let steps: [Step]

    var doneCount: Int { steps.count(where: \.isDone) }
    var remaining: [Step] { steps.filter { !$0.isDone } }
    var memory: Step? { steps.first { $0.key == .memoire } }
}

/// La jauge de la Porte et ce qu'il reste à faire, sous le bandeau de
/// Découvrir, tant que CinéMatch est fermé.
struct DoorProgressLine: View {
    let progress: DoorProgress
    /// Le détail des étapes.
    let onOpen: () -> Void
    /// La planche d'une étape de goût.
    let onStart: (DoorArtifactKey) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isLarge: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DoorGauge(steps: progress.steps)

            if let memory = progress.memory, !memory.isDone {
                summary(
                    title: filling(memory.target - memory.current),
                    detail: isLarge ? nil : doneText,
                    count: "\(memory.shownCurrent)/\(memory.target)"
                )
            } else if let next = progress.remaining.first(where: \.isTaste) {
                // En très grand texte le bloc prenait la place de l'affiche :
                // une ligne nomme l'étape, son bouton est dans le détail.
                if isLarge {
                    summary(title: tasteDetail(next), detail: nil, count: nil)
                } else {
                    nextBlock(next)
                }
            } else if let next = progress.remaining.first {
                summary(
                    title: leftText,
                    detail: isLarge ? nil : String(localized: "Ajoute un genre que tu n'as pas encore", bundle: .app),
                    count: "\(next.shownCurrent)/\(next.target)"
                )
            } else {
                // Tout est là et le serveur ne l'a pas encore confirmé.
                summary(title: String(localized: "CinéMatch se débloque…", bundle: .app), detail: isLarge ? nil : doneText, count: nil)
            }
        }
    }

    private func summary(title: String, detail: String?, count: String?) -> some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .planFont(14.5, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                    if let detail {
                        Text(detail)
                            .planFont(13)
                            .foregroundStyle(Ink.ink2)
                    }
                }
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let count {
                    Text(verbatim: count)
                        .planFont(14)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .planFont(12, weight: .semibold)
                    .foregroundStyle(Ink.ink2)
            }
            .frame(minHeight: 44)
            .padding(.top, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
    }

    private func nextBlock(_ step: DoorProgress.Step) -> some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    Image(step.key.assetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(leftText)
                            .planFont(14.5, weight: .semibold)
                            .foregroundStyle(Ink.ink)
                        Text(tasteDetail(step))
                            .planFont(13)
                            .foregroundStyle(Ink.ink2)
                    }
                    .monospacedDigit()
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.98))

            Button {
                onStart(step.key)
            } label: {
                Text(step.key == .coeur
                     ? String(localized: "Choisir", bundle: .app)
                     : String(localized: "Commencer", bundle: .app))
                    .planFont(14.5, weight: .semibold)
                    .foregroundStyle(Ink.ground)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            }
            .buttonStyle(PressableScaleStyle())
            .fixedSize()
        }
        .padding(12)
        .background(Ink.ground2)
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Color(hex: step.key.hue), lineWidth: 1)
        )
        .padding(.top, 10)
    }

    private func filling(_ missing: Int) -> String {
        switch (progress.series, max(1, missing)) {
        case (true, 1): String(localized: "Encore 1 série à ajouter", bundle: .app)
        case (true, let count): String(localized: "Encore \(count) séries à ajouter", bundle: .app)
        case (false, 1): String(localized: "Encore 1 film à ajouter", bundle: .app)
        case (false, let count): String(localized: "Encore \(count) films à ajouter", bundle: .app)
        }
    }

    private var doneText: String {
        progress.doneCount <= 1
            ? String(localized: "\(progress.doneCount) étape sur \(progress.steps.count)", bundle: .app)
            : String(localized: "\(progress.doneCount) étapes sur \(progress.steps.count)", bundle: .app)
    }

    private var leftText: String {
        progress.remaining.count == 1
            ? String(localized: "Plus qu'une étape", bundle: .app)
            : String(localized: "Plus que \(progress.remaining.count) étapes", bundle: .app)
    }

    private func tasteDetail(_ step: DoorProgress.Step) -> String {
        step.key == .coeur
            ? String(localized: "Choisis tes coups de cœur · \(step.shownCurrent) sur \(step.target)", bundle: .app)
            : String(localized: "Dis ce qui t'a déçu · \(step.shownCurrent) sur \(step.target)", bundle: .app)
    }
}

/// Un segment par étape, à sa couleur, rempli à sa mesure.
struct DoorGauge: View {
    let steps: [DoorProgress.Step]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(steps) { step in
                Rectangle()
                    .fill(Ink.rule)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Rectangle()
                                .fill(Color(hex: step.key.hue))
                                .frame(width: proxy.size.width * step.fraction)
                        }
                    }
                    .frame(height: 3)
            }
        }
        .animation(Metrics.shift, value: steps)
        .accessibilityHidden(true)
    }
}

/// Le détail des étapes, ouvert depuis la jauge de Découvrir.
struct DoorStepsSheet: View {
    let progress: DoorProgress
    let door: DoorState
    let onStart: (DoorArtifactKey) -> Void

    @State private var height: CGFloat = 440
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(progress.series
                     ? String(localized: "Pour ouvrir CinéMatch des séries", bundle: .app)
                     : String(localized: "Pour ouvrir CinéMatch", bundle: .app))
                    .planTitle(22)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 16)

                ForEach(progress.steps) { step in
                    PlanEdge()
                    row(step)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 30)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground2)
    }

    private func row(_ step: DoorProgress.Step) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    Image(step.key.assetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 42, height: 42)
                        .saturation(step.isDone ? 1 : 0)
                        .brightness(step.isDone ? 0 : -0.2)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.key.displayName(series: progress.series))
                        .planFont(15, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                    Text(step.key.condition(in: door))
                        .planFont(13)
                        .foregroundStyle(Ink.ink2)
                    if typeSize.isAccessibilitySize { count(step) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize { count(step).fixedSize() }
            }
            .accessibilityElement(children: .combine)

            if !step.isDone, step.isTaste {
                // En très grand texte le libellé entier était tronqué.
                PlanButton(title: typeSize.isAccessibilitySize ? shortTitle(step.key) : step.key.actionTitle,
                           height: Metrics.control) { onStart(step.key) }
            }
        }
        .padding(.vertical, 14)
    }

    private func shortTitle(_ key: DoorArtifactKey) -> String {
        key == .coeur ? String(localized: "Choisir", bundle: .app) : String(localized: "Commencer", bundle: .app)
    }

    private func count(_ step: DoorProgress.Step) -> some View {
        Text(step.isDone
             ? String(localized: "Faite", bundle: .app)
             : String(localized: "\(step.shownCurrent) sur \(step.target)", bundle: .app))
            .planFont(13)
            .monospacedDigit()
            .foregroundStyle(Ink.ink2)
    }
}

/// La planche d'une étape de goût, demandée hors de l'onglet CinéMatch.
struct DoorGridRequest: Identifiable, Equatable {
    let kind: TasteGridKind
    let format: MediaFormat

    var id: String { "\(kind.rawValue)-\(format.rawValue)" }

    init(_ key: DoorArtifactKey, format: MediaFormat) {
        kind = key == .coeur ? .loved : .disliked
        self.format = format
    }
}

#Preview("Jauge") {
    ZStack {
        Ink.ground.ignoresSafeArea()
        VStack(spacing: 32) {
            DoorProgressLine(
                progress: DoorProgress(series: false, steps: [
                    .init(key: .memoire, current: 32, target: 50, isDone: false),
                    .init(key: .eventail, current: 6, target: 6, isDone: true),
                    .init(key: .coeur, current: 3, target: 6, isDone: false),
                    .init(key: .deceptions, current: 0, target: 12, isDone: false),
                ]),
                onOpen: {}, onStart: { _ in }
            )
            DoorProgressLine(
                progress: DoorProgress(series: false, steps: [
                    .init(key: .memoire, current: 50, target: 50, isDone: true),
                    .init(key: .eventail, current: 6, target: 6, isDone: true),
                    .init(key: .coeur, current: 6, target: 6, isDone: true),
                    .init(key: .deceptions, current: 0, target: 12, isDone: false),
                ]),
                onOpen: {}, onStart: { _ in }
            )
        }
        .padding(.horizontal, Metrics.margin)
    }
}
