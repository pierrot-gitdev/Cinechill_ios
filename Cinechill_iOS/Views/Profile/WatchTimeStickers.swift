//
//  WatchTimeStickers.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les cinq stickers sans fond, à poser sur une photo en story.
///
/// Ce sont des images, pas de l'interface : leurs tailles sont fixes, hors
/// Dynamic Type, pour que l'image exportée soit la même sur tous les iPhone.
nonisolated enum WatchSticker: String, CaseIterable, Identifiable, Sendable {
    case crown
    case split
    case number
    case hours
    case line

    var id: String { rawValue }

    var name: String {
        switch self {
        case .crown: String(localized: "Couronne", bundle: .app)
        case .split: String(localized: "Bloc", bundle: .app)
        case .number: String(localized: "Chiffre", bundle: .app)
        case .hours: String(localized: "Heures", bundle: .app)
        case .line: String(localized: "Ligne", bundle: .app)
        }
    }
}

/// Blanc pour une photo sombre, noir pour une photo claire.
enum StickerInk {
    case white
    case black

    var main: Color { self == .white ? .white : Color(hex: 0x050A16) }
    var film: Color { self == .white ? Ink.light : Color(hex: 0x050A16) }
    var series: Color { main.opacity(self == .white ? 0.62 : 0.42) }
}

struct WatchStickerView: View {
    let sticker: WatchSticker
    let watch: WatchTime
    let ink: StickerInk

    private var duration: WatchDuration { WatchDuration(minutes: watch.totalMinutes) }
    private var onScreen: String { String(localized: "devant l'écran", bundle: .app) }

    var body: some View {
        content
            .foregroundStyle(ink.main)
            .compositingGroup()
            // L'ombre tient le blanc sur une photo claire par endroits.
            .shadow(color: .black.opacity(ink == .white ? 0.45 : 0), radius: 7, y: 1)
            // La place de l'ombre dans l'image exportée.
            .padding(20)
            .fixedSize()
    }

    @ViewBuilder
    private var content: some View {
        switch sticker {
        case .crown: crown
        case .split: split
        case .number: number
        case .hours: hours
        case .line: line
        }
    }

    private var crown: some View {
        ZStack {
            LaurelLeaves(acquired: Distinction.leavesPerBranch, showsAcquired: true, includesStems: true)
                .fill(ink.main)
                .frame(width: 340, height: 340)
            VStack(spacing: 0) {
                bigValue(104)
                secondLine(22)
                caps(onScreen).padding(.top, 10)
                mark.padding(.top, 10)
            }
            .frame(width: 180)
            // Remonté : les branches se referment vers le bas.
            .offset(y: -14)
        }
    }

    private var split: some View {
        VStack(alignment: .leading, spacing: 14) {
            caps(String(localized: "Temps passé devant l'écran", bundle: .app))
            row(size: 60)
            GeometryReader { proxy in
                let share = Double(watch.movieMinutes) / Double(max(1, watch.totalMinutes))
                HStack(spacing: 3) {
                    Rectangle().fill(ink.film).frame(width: max(0, proxy.size.width - 3) * share)
                    Rectangle().fill(ink.series)
                }
            }
            .frame(height: 9)
            HStack {
                key(ink.film, "\(String(localized: "Films", bundle: .app)) \(WatchDuration.hours(minutes: watch.movieMinutes))")
                Spacer(minLength: 12)
                key(ink.series, "\(String(localized: "Séries", bundle: .app)) \(WatchDuration.hours(minutes: watch.seriesMinutes))")
            }
            mark
        }
        .frame(width: 300)
    }

    private var number: some View {
        VStack(spacing: 0) {
            bigValue(180)
            secondLine(38)
            caps(onScreen).padding(.top, 14)
            mark.padding(.top, 20)
        }
        .frame(width: 320)
    }

    private var hours: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(size: 52)
            caps(onScreen)
            HourGrid(watch: watch, ink: ink)
            HStack(spacing: 16) {
                key(ink.film, String(localized: "Films", bundle: .app))
                key(ink.series, String(localized: "Séries", bundle: .app))
                Spacer(minLength: 0)
                mark
            }
        }
        .frame(width: 300)
    }

    private var line: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Rectangle().fill(ink.film).frame(width: 10, height: 10)
                Text("\(duration.compact) devant l'écran", bundle: .app)
                    .font(.system(size: 28, weight: .light))
                    .monospacedDigit()
            }
            mark.padding(.leading, 20)
        }
    }

    // MARK: - Les pièces

    private var mark: some View {
        Text(verbatim: "Cinechill").font(.system(size: 14, weight: .semibold))
    }

    private func caps(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(2)
            .textCase(.uppercase)
    }

    private func bigValue(_ size: CGFloat) -> some View {
        Text(verbatim: "\(duration.main.value)")
            .font(.system(size: size, weight: .thin))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    /// « jours et 3 h », sous le grand chiffre.
    private func secondLine(_ size: CGFloat) -> some View {
        let text: String = if let rest = duration.rest {
            String(localized: "\(duration.main.word) et \("\(rest.value) \(rest.unit)")", bundle: .app)
        } else {
            duration.main.word
        }
        return Text(text)
            .font(.system(size: size, weight: .light))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func row(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            part(duration.main, size: size)
            if let rest = duration.rest {
                part(rest, size: size)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func part(_ part: WatchDuration.Part, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: "\(part.value)")
                .font(.system(size: size, weight: .thin))
                .monospacedDigit()
            Text(verbatim: part.unit)
                .font(.system(size: size * 0.36, weight: .regular))
        }
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 7) {
            Rectangle().fill(color).frame(width: 9, height: 9)
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
    }
}

/// Une case par heure, une ligne par jour. Au-delà de trente jours, la case
/// vaut un jour, sans quoi le sticker dépasserait la photo.
private struct HourGrid: View {
    let watch: WatchTime
    let ink: StickerInk

    private static let width: CGFloat = 300
    private static let gap: CGFloat = 2

    private var usesDays: Bool { watch.totalMinutes > 30 * 1440 }
    private var unit: Int { usesDays ? 1440 : 60 }
    private var columns: Int { usesDays ? 30 : 24 }
    private var total: Int { max(1, watch.totalMinutes / unit) }
    private var films: Int { min(total, watch.movieMinutes / unit) }
    private var side: CGFloat {
        (Self.width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
    }
    private var height: CGFloat {
        let rows = (total + columns - 1) / columns
        return CGFloat(rows) * (side + Self.gap) - Self.gap
    }

    var body: some View {
        Canvas { context, _ in
            for index in 0 ..< total {
                let cell = CGRect(
                    x: CGFloat(index % columns) * (side + Self.gap),
                    y: CGFloat(index / columns) * (side + Self.gap),
                    width: side, height: side
                )
                context.fill(Path(cell), with: .color(index < films ? ink.film : ink.series))
            }
        }
        .frame(width: Self.width, height: height)
    }
}
