//
//  WatchTime.swift
//  Cinechill_iOS
//

import Foundation

/// Le temps passé devant l'écran : la somme des durées de la Galerie.
///
/// La durée de chaque titre est écrite par le serveur à l'ajout
/// (`recordRuntime`) : ici on ne fait que sommer.
///
/// Le serveur refait la même addition pour le profil public
/// (`watch-time.ts`) : toute règle changée ici change aussi là-bas.
nonisolated struct WatchTime: Hashable, Sendable {
    var movieMinutes = 0
    var seriesMinutes = 0
    /// Des titres dont TMDB ne connaît pas la durée.
    var unknownCount = 0
    /// Des titres dont la durée n'a pas encore été demandée.
    var pendingCount = 0

    var totalMinutes: Int { movieMinutes + seriesMinutes }

    init(movieMinutes: Int = 0, seriesMinutes: Int = 0, unknownCount: Int = 0, pendingCount: Int = 0) {
        self.movieMinutes = movieMinutes
        self.seriesMinutes = seriesMinutes
        self.unknownCount = unknownCount
        self.pendingCount = pendingCount
    }

    /// Un film compte sa durée ; une saison, ses épisodes sortis. Un film
    /// « pas aimé » compte aussi : il a été vu.
    init(entries: [GalleryEntry]) {
        for entry in entries {
            let minutes: Int
            if let season = entry.seasonFacts {
                minutes = max(0, season.episodeRuntime ?? 0)
                    * max(0, season.airedEpisodes ?? season.episodes ?? 0)
                seriesMinutes += minutes
            } else {
                // Vu trois fois, il compte trois fois.
                minutes = max(0, entry.runtime ?? 0) * entry.viewCount
                movieMinutes += minutes
            }
            guard minutes == 0 else { continue }
            // `runtime` posé, même à 0 : le serveur a déjà demandé.
            if entry.runtime != nil {
                unknownCount += 1
            } else if (entry.seasonFacts?.episodeRuntime ?? 0) <= 0 {
                pendingCount += 1
            }
        }
    }
}

/// Une durée en heures, comme elle se lit : « 246 h », « 4 h 20 min ».
///
/// Jamais de jours. Les minutes ne se disent que sous dix heures : au-delà,
/// elles n'apprennent plus rien.
nonisolated struct WatchDuration: Hashable, Sendable {
    struct Part: Hashable, Sendable {
        let value: Int
        let unit: String
        /// L'unité en toutes lettres, quand elle suit seule un grand chiffre.
        let word: String

        /// « 1 246 » : passé mille heures, le nombre se lit par tranches.
        var number: String { value.formatted(.number.locale(AppLanguage.current.locale)) }
    }

    let main: Part
    let rest: Part?

    init(minutes: Int) {
        let hours = minutes / 60
        let remainder = minutes % 60

        if minutes > 0, hours == 0 {
            main = Part(
                value: minutes, unit: "min",
                word: minutes == 1
                    ? String(localized: "minute", bundle: .app)
                    : String(localized: "minutes", bundle: .app)
            )
            rest = nil
        } else {
            main = Part(
                value: hours, unit: "h",
                word: hours <= 1
                    ? String(localized: "heure", bundle: .app)
                    : String(localized: "heures", bundle: .app)
            )
            rest = hours < 10 && remainder > 0
                ? Part(value: remainder, unit: "min", word: "min") : nil
        }
    }

    /// « 246 h », pour une ligne seule et pour VoiceOver.
    var compact: String {
        let first = "\(main.number) \(main.unit)"
        guard let rest else { return first }
        return "\(first) \(rest.number) \(rest.unit)"
    }

    /// Les heures d'une part (films ou séries), pour la légende.
    static func hours(minutes: Int) -> String {
        if minutes > 0, minutes < 60 { return "\(minutes) min" }
        // Sous dix heures, les minutes pèsent encore : « 1 h 38 ».
        if minutes < 600, minutes % 60 > 0 {
            return "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
        }
        return "\((minutes / 60).formatted(.number.locale(AppLanguage.current.locale))) h"
    }
}
