//
//  ShareWall.swift
//  CinechillShare
//

import SwiftUI
import UIKit

/// Le mur d'affiches derrière le cadre : trois colonnes qui défilent vers le
/// haut, comme un catalogue qu'on parcourt.
///
/// Au repos il est presque éteint et lent. Pendant la recherche il s'éclaire
/// et accélère. Quand le film est trouvé, il passe flou derrière l'affiche.
/// La vitesse change en douceur : une animation SwiftUI répétée repartirait
/// de zéro à chaque changement et ferait sauter les colonnes, d'où le
/// défilement calculé image par image (`WallMotion`).
///
/// Dans l'app, les tuiles portent les affiches de la bibliothèque de
/// l'utilisateur. Dans l'extension de partage, qui n'a pas la bibliothèque
/// et peu de mémoire, elles restent des aplats.
struct ShareWall: View {
    enum Mood: Equatable {
        case rest, searching, focused
    }

    let posters: [URL]
    let mood: Mood

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = WallMotion()
    @State private var images: [Int: Image] = [:]

    /// Douze tuiles par colonne suffisent : la suite se répète.
    private static let tilesPerColumn = 12
    private static let gap: CGFloat = 10
    /// Vitesse de chaque colonne, en écrans de tuile par seconde : trois
    /// vitesses pour que le mur ne bouge pas d'un bloc.
    private static let columnSpeeds: [CGFloat] = [1, 1.28, 0.82]
    /// Décalage de départ de chaque colonne.
    private static let columnStarts: [CGFloat] = [0, -90, -40]
    /// Les aplats, tirés du sol de l'app : jamais plus clairs qu'une affiche
    /// éteinte.
    private static let tints: [Color] = [
        Color(hex: 0x2E3A3F), Color(hex: 0x4A3B1F), Color(hex: 0x26323A), Color(hex: 0x3B2A22),
        Color(hex: 0x2F2A3A), Color(hex: 0x3A3326), Color(hex: 0x22302B), Color(hex: 0x41302A),
        Color(hex: 0x2B2E33), Color(hex: 0x36291F),
    ]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let offset = motion.advance(to: timeline.date, speed: targetSpeed)
            Canvas { context, size in
                draw(in: &context, size: size, offset: offset)
            }
        }
        .opacity(opacity)
        .blur(radius: mood == .focused ? 8 : 0)
        .scaleEffect(mood == .focused && !reduceMotion ? 1.08 : 1)
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.45), value: mood)
        .task(id: posters) { await loadPosters() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var targetSpeed: CGFloat {
        switch mood {
        case .rest: 0.32
        case .searching: 1
        case .focused: 0.12
        }
    }

    private var opacity: Double {
        switch mood {
        case .rest: 0.13
        case .searching: 0.55
        case .focused: 0.1
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, offset: CGFloat) {
        let gap = Self.gap
        // Le mur déborde de l'écran de chaque côté : on ne voit jamais le
        // bord d'une colonne.
        let overhang: CGFloat = 30
        let columnWidth = (size.width + overhang * 2 - gap * 2) / 3
        let tileHeight = columnWidth * 1.5
        let step = tileHeight + gap
        let cycle = step * CGFloat(Self.tilesPerColumn)
        // 300 points par seconde à pleine vitesse sur une colonne de 140 :
        // le défilement de la maquette, ramené à la taille réelle.
        let pixelsPerUnit = step * 1.33

        for column in 0..<3 {
            let x = -overhang + CGFloat(column) * (columnWidth + gap)
            let travelled = (offset * Self.columnSpeeds[column] * pixelsPerUnit)
                .truncatingRemainder(dividingBy: cycle)
            var y = Self.columnStarts[column] - travelled
            var index = 0
            while y < size.height {
                if y + tileHeight > 0 {
                    let rect = CGRect(x: x, y: y, width: columnWidth, height: tileHeight)
                    let path = Path(roundedRect: rect, cornerRadius: 3)
                    let tile = (index * 3 + column * 4) % Self.tilesPerColumn
                    context.fill(path, with: .color(Self.tints[tile % Self.tints.count]))
                    if let image = images[(tile + column * Self.tilesPerColumn) % max(posters.count, 1)] {
                        var clipped = context
                        clipped.clip(to: path)
                        clipped.draw(image, in: rect)
                    }
                }
                y += step
                index += 1
            }
        }
    }

    /// Les petites affiches (92 points de large) : le mur reste sombre ou
    /// flou, une image plus grande ne se verrait pas et coûterait de la
    /// mémoire.
    private func loadPosters() async {
        let urls = Array(posters.prefix(Self.tilesPerColumn * 3))
        guard !urls.isEmpty else { return }
        await withTaskGroup(of: (Int, UIImage?).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask {
                    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return (index, nil) }
                    return (index, UIImage(data: data))
                }
            }
            for await (index, image) in group {
                guard let image else { continue }
                images[index] = Image(uiImage: image)
            }
        }
    }
}

/// Le défilement accumulé du mur. La vitesse rejoint sa cible en un quart
/// de seconde environ, sans jamais repartir de zéro.
///
/// Une classe gardée dans un `@State` et jamais observée : la mettre à jour
/// pendant le calcul de la vue ne relance pas ce calcul.
final class WallMotion {
    private var lastDate: Date?
    private var speed: CGFloat = 0.32
    private var offset: CGFloat = 0

    func advance(to date: Date, speed target: CGFloat) -> CGFloat {
        defer { lastDate = date }
        guard let lastDate else {
            speed = target
            return offset
        }
        // Une pause longue (appli en arrière-plan) ne doit pas faire bondir
        // le mur au retour.
        let elapsed = min(max(date.timeIntervalSince(lastDate), 0), 1.0 / 20)
        speed += (target - speed) * min(1, CGFloat(elapsed) * 4)
        offset += speed * CGFloat(elapsed)
        return offset
    }
}
