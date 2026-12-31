//
//  TitleFont.swift
//  Cinechill_iOS
//

import SwiftUI

/// Jost, la police des titres et des grands chiffres. Les petits textes gardent
/// la police système, plus lisible sous 16 pt.
///
/// Les deux fichiers de `Fonts/` viennent de Jost (licence OFL), figée à deux
/// graisses, avec la hauteur de ligne de San Francisco : changer de police ne
/// décale pas les écrans. Ils sont déclarés dans l'`Info.plist` de l'app, du
/// partage et du widget.
nonisolated enum TitleFont {
    /// Interlettrage d'un titre, en fraction de la taille.
    static let kerningRatio: CGFloat = -0.011

    /// Un titre. `size` est déjà à l'échelle du texte de l'iPhone : `fixedSize`
    /// évite de l'agrandir une seconde fois.
    static func title(_ size: CGFloat) -> Font {
        .custom("Jost-SemiBold", fixedSize: size)
    }

    /// Un grand chiffre, un cran plus fin : à 54 pt, la graisse d'un titre
    /// l'emporterait sur le reste de l'écran.
    static func figure(_ size: CGFloat) -> Font {
        .custom("Jost-Medium", fixedSize: size)
    }
}
