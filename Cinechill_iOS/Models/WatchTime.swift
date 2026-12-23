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

/// Une durée découpée comme elle se lit : « 18 jours 3 h », « 14 h 20 min ».
///
/// Deux unités au plus. Au-delà d'un jour, les minutes ne disent plus rien.
nonisolated struct WatchDuration: Hashable, Sendable {
    struct Part: Hashable, Sendable {
        let value: Int
        let unit: String
        /// L'unité en toutes lettres, quand elle suit seule un grand chiffre.
        let word: String
    }

    let main: Part
    let rest: Part?

    init(minutes: Int) {
        let days = minutes / 1440
        let hours = minutes % 1440 / 60
        let remainder = minutes % 60

        if days > 0 {
            let unit = days == 1
                ? String(localized: "jour", bundle: .app)
                : String(localized: "jours", bundle: .app)
            main = Part(value: days, unit: unit, word: unit)
            rest = hours > 0 ? Self.short(hours, "h") : nil
        } else if minutes >= 60 {
            main = Part(
                value: hours, unit: "h",
                word: hours == 1
                    ? String(localized: "heure", bundle: .app)
                    : String(localized: "heures", bundle: .app)
            )
            rest = remainder > 0 ? Self.short(remainder, "min") : nil
        } else if minutes > 0 {
            main = Part(
                value: minutes, unit: "min",
                word: minutes == 1
                    ? String(localized: "minute", bundle: .app)
                    : String(localized: "minutes", bundle: .app)
            )
            rest = nil
        } else {
            main = Part(value: 0, unit: "h", word: String(localized: "heure", bundle: .app))
            rest = nil
        }
    }

    private static func short(_ value: Int, _ unit: String) -> Part {
        Part(value: value, unit: unit, word: unit)
    }

    /// « 18 j 3 h », pour une ligne seule.
    var compact: String {
        let first = isDays
            ? "\(main.value) \(String(localized: "j", bundle: .app))"
            : "\(main.value) \(main.unit)"
        guard let rest else { return first }
        return "\(first) \(rest.value) \(rest.unit)"
    }

    /// En toutes lettres, pour VoiceOver.
    var spoken: String {
        guard let rest else { return "\(main.value) \(main.unit)" }
        return "\(main.value) \(main.unit) \(rest.value) \(rest.unit)"
    }

    private var isDays: Bool { main.unit != "h" && main.unit != "min" }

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
