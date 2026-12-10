//
//  ShareDesign.swift
//  CinechillShare
//

import SwiftUI

/// Les quelques jetons de `CinechillDesign.swift` dont la feuille de partage
/// a besoin, recopiés plutôt que partagés : le fichier de l'app tire avec
/// lui des vues et des services qui n'ont rien à faire dans une extension.
/// Les valeurs doivent rester celles de `Ink` et `Metrics`.
enum ShareInk {
    static let ground = CinechillPalette.night
    static let ground2 = CinechillPalette.nightRaised
    static let paper = Color(hex: 0xF3F0E8)
    static let ink = Color(hex: 0xDCD8CD)
    static let ink2 = Color(hex: 0xBCB7A4)
    static let ink3 = Color(hex: 0x8A8678)
    static let rule = Color(hex: 0xDCD8CD).opacity(0.14)
    static let ruleSet = Color(hex: 0xDCD8CD).opacity(0.28)
    static let light = CinechillPalette.light
    static let warn = Color(hex: 0xF2A06A)
}

enum ShareMetrics {
    static let margin: CGFloat = 24
    static let radius: CGFloat = 3
    static let control: CGFloat = 44
    static let button: CGFloat = 52
    static let shift = Animation.easeOut(duration: 0.18)
}

/// La police système à une taille qui suit Dynamic Type, comme `planFont`.
private struct ShareScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let kerningRatio: CGFloat?

    init(size: CGFloat, weight: Font.Weight, kerningRatio: CGFloat?) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: size >= 20 ? .title2 : size >= 14 ? .body : .footnote)
        self.weight = weight
        self.kerningRatio = kerningRatio
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if let kerningRatio {
            content
                .font(.system(size: size, weight: weight))
                .kerning(size * kerningRatio)
        } else {
            content.font(.system(size: size, weight: weight))
        }
    }
}

extension View {
    func shareFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(ShareScaledFont(size: size, weight: weight, kerningRatio: nil))
    }

    /// L'échelle de titre de l'app : graisse fine, interlettrage resserré.
    func shareTitle(_ size: CGFloat = 22) -> some View {
        modifier(ShareScaledFont(size: size, weight: .light, kerningRatio: -0.028))
    }
}

/// Le point de lumière de l'app (`PlanLight`).
struct ShareLight: View {
    var tint: Color = ShareInk.light
    var size: CGFloat = 5

    var body: some View {
        Rectangle().fill(tint).frame(width: size, height: size)
    }
}

/// Le bouton qui referme la vue : « Retour » et son chevron dans l'app, où
/// la vue occupe tout l'écran ; « Annuler » dans la feuille de partage.
struct ShareCloseButton: View {
    let isBack: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isBack {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(isBack ? String(localized: "Retour", bundle: .app) : String(localized: "Annuler", bundle: .app))
                    .shareFont(14)
            }
            .foregroundStyle(ShareInk.ink2)
            .frame(minHeight: ShareMetrics.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(SharePressStyle())
    }
}

/// Un appui qui répond tout de suite, sans attendre la fin du geste.
struct SharePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
