//
//  UnlockToast.swift
//  Cinechill_iOS
//

import SwiftUI

/// Ce qu'on vient de débloquer en balayant : une étape de CinéMatch, un badge,
/// une entrée au hall of fame, un palier du soir.
///
/// Dans Découvrir, ces nouvelles ne prennent plus l'écran : un plein écran au
/// milieu d'une série de balayages coupait le geste et décevait. Elles
/// descendent en haut, sur le bandeau, et le deck reste sous le doigt.
struct UnlockNotice: Identifiable {
    enum Art {
        case door(DoorArtifactKey)
        case badge(Badge)
        case distinction(Distinction)
        case artist(HallArtist)
        case count
    }

    let id: String
    let art: Art
    let title: String
    var detail: String?
    /// Ce qu'un toucher ouvre. Sans lui, le toucher referme.
    var open: (() -> Void)?
}

/// La file des annonces, une à la fois.
@Observable
@MainActor
final class UnlockToasts {
    private(set) var queue: [UnlockNotice] = []

    var current: UnlockNotice? { queue.first }

    func show(_ notice: UnlockNotice) {
        guard !queue.contains(where: { $0.id == notice.id }) else { return }
        queue.append(notice)
    }

    func dismiss(_ id: String) {
        queue.removeAll { $0.id == id }
    }
}

/// L'annonce affichée, à poser en haut de l'écran.
struct UnlockToastHost: View {
    let toasts: UnlockToasts

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if let notice = toasts.current {
                UnlockToastView(notice: notice) { toasts.dismiss(notice.id) }
                    .id(notice.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .animation(.easeOut(duration: 0.25), value: toasts.current?.id)
    }
}

private struct UnlockToastView: View {
    let notice: UnlockNotice
    let onDismiss: () -> Void

    var body: some View {
        Button {
            onDismiss()
            notice.open?()
        } label: {
            HStack(spacing: 12) {
                art
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title)
                        .planFont(14.5, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                    if let detail = notice.detail {
                        Text(detail)
                            .planFont(13)
                            .foregroundStyle(Ink.ink2)
                    }
                }
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Ink.ground3, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(Ink.ruleSet, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // Un glissement vers le haut la renvoie sans rien ouvrir.
        .highPriorityGesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.height < 0 { onDismiss() }
            }
        )
        .task {
            // Une feuille passe devant : l'annonce attend qu'elle se referme,
            // sinon elle s'éteindrait sans avoir été vue.
            while isCovered {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            Haptics.success()
            AccessibilityNotification.Announcement(
                [notice.title, notice.detail].compactMap(\.self).joined(separator: ". ")
            ).post()
            try? await Task.sleep(for: .milliseconds(3200))
            guard !Task.isCancelled else { return }
            onDismiss()
        }
    }

    private var isCovered: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.rootViewController?.presentedViewController != nil
    }

    @ViewBuilder
    private var art: some View {
        switch notice.art {
        case .door(let key):
            Image(key.assetName).resizable().scaledToFit()
        case .badge(let badge):
            BadgeView(badge: badge, isUnlocked: true, size: 40)
        case .distinction(let distinction):
            DistinctionEmblem(distinction: distinction)
                .stroke(distinction.accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .padding(3)
        case .artist(let artist):
            HallPortrait(artist, isSmall: true).frame(width: 30)
        case .count:
            PlanLight()
        }
    }
}
