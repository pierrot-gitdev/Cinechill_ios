//
//  WatchlistExpiry.swift
//  Cinechill_iOS
//

import Foundation

/// Le temps qu'il reste à un film dans la watchlist.
///
/// Un film y reste 90 jours, puis le serveur l'en retire : `expiresAt` est
/// écrit par lui, jamais calculé ici. Les jours se comptent en **jours de
/// calendrier** sur le téléphone, et non en tranches de 24 heures : « Dernier
/// jour » doit vouloir dire aujourd'hui, à 8 h comme à 23 h, y compris le
/// week-end du changement d'heure.
struct WatchlistExpiry: Hashable {
    static let lifetimeDays = 90
    /// À partir de là, le film monte en haut de la liste.
    static let soonDays = 14

    /// 0 le jour même. Jamais négatif : la purge du serveur passe une fois par
    /// jour, et un film dont l'échéance vient de passer vit son dernier jour.
    let daysLeft: Int

    init(expiresAt: Date, now: Date, calendar: Calendar) {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: expiresAt)
        ).day ?? 0
        daysLeft = max(0, days)
    }

    var isSoon: Bool { daysLeft <= Self.soonDays }

    /// La part du délai qui reste, pour le filet.
    var fraction: Double {
        min(1, Double(daysLeft) / Double(Self.lifetimeDays))
    }

    /// « Encore 43 jours », « Plus que 9 jours », « Dernier jour ».
    var label: String {
        switch daysLeft {
        case 0: String(localized: "Dernier jour", bundle: .app)
        case 1: String(localized: "Plus qu'un jour", bundle: .app)
        case ...Self.soonDays: String(localized: "Plus que \(daysLeft) jours", bundle: .app)
        default: String(localized: "Encore \(daysLeft) jours", bundle: .app)
        }
    }

    /// La même chose en phrase, pour la carte « Ce soir ».
    var sentence: String {
        switch daysLeft {
        case 0: String(localized: "Dernier jour pour le voir.", bundle: .app)
        case 1: String(localized: "Plus qu'un jour pour le voir.", bundle: .app)
        case ...Self.soonDays: String(localized: "Plus que \(daysLeft) jours pour le voir.", bundle: .app)
        default: String(localized: "Encore \(daysLeft) jours pour le voir.", bundle: .app)
        }
    }
}

extension WatchlistEntry {
    /// `nil` sans échéance (serveur ou compte pas encore à jour), et pour ce
    /// qu'on ne peut pas encore voir : une saison dont l'épisode n'est pas
    /// sorti, un film qui n'est pas sorti. Leur délai attend avec eux.
    func expiry(now: Date = .now, calendar: Calendar = .current) -> WatchlistExpiry? {
        guard let expiresAt, !isAwaitingEpisode, !isUnreleasedFilm(now: now, calendar: calendar)
        else { return nil }
        return WatchlistExpiry(expiresAt: expiresAt, now: now, calendar: calendar)
    }

    /// Le film sort après aujourd'hui. Une date absente ou réduite à l'année
    /// ne permet pas de l'affirmer. `releaseDate` est en calendrier grégorien,
    /// quel que soit celui du téléphone.
    func isUnreleasedFilm(now: Date, calendar: Calendar) -> Bool {
        guard mediaType == .movie, let releaseDate, releaseDate.count == 10 else { return false }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: now)
        let today = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        return releaseDate > today
    }
}

extension WatchlistItem {
    /// Même règle que l'entrée, avec les épisodes sortis à jour.
    func expiry(now: Date, calendar: Calendar = .current) -> WatchlistExpiry? {
        isAwaitingEpisode ? nil : entry.expiry(now: now, calendar: calendar)
    }
}
