//
//  BadgeTally.swift
//  Cinechill_iOS
//

import Foundation

/// Ce que les badges lisent dans la bibliothèque.
struct BadgeFacts {
    let films: [GalleryEntry]
    /// `nil` tant que la watchlist n'est pas arrivée : une liste vide ferait
    /// croire qu'on vient d'en venir à bout.
    let watchlistCount: Int?
}

/// Où en sont les badges de galerie, comptés sur le téléphone.
///
/// **Ce compte n'attribue rien.** Le serveur reste seul à décerner un badge ;
/// ceci dit seulement s'il vaut la peine de l'appeler. Il l'était à chaque film
/// ajouté, et relisait chaque fois la galerie entière : cent films balayés
/// coûtaient cent appels et des milliers de lectures, pour deux ou trois badges.
///
/// Les règles sont celles de `computeBadgeStates`, côté serveur ; les seuils,
/// eux, viennent de sa dernière réponse. Une règle qui changerait là-bas sans
/// changer ici retarderait une félicitation, sans rien perdre.
struct BadgeTally {
    private let counts: [String: Int]

    /// `nil` pour un badge qui ne se compte pas sur la galerie.
    subscript(id: String) -> Int? { counts[id] }

    init(films: [GalleryEntry]) {
        var decades = Set<Int>()
        var genres: [Int: Int] = [:]
        var directors: [String: Int] = [:]
        var owned: [Int: Int] = [:]
        var totals: [Int: Int] = [:]
        var days = Set<Date>()
        var preSeventies = 0
        var nightAdds = 0
        let calendar = Self.calendar

        for film in films {
            if let year = film.releaseDate.flatMap({ Int($0.prefix(4)) }) {
                decades.insert(year / 10)
                if year < 1970 { preSeventies += 1 }
            }
            for genre in film.genreIds { genres[genre, default: 0] += 1 }
            if let director = film.director { directors[director, default: 0] += 1 }
            if let saga = film.collectionId {
                owned[saga, default: 0] += 1
                if let total = film.collectionTotal { totals[saga] = total }
            }
            if film.addedAt != .distantPast {
                days.insert(calendar.startOfDay(for: film.addedAt))
                if (2 ..< 5).contains(calendar.component(.hour, from: film.addedAt)) { nightAdds += 1 }
            }
        }

        let streak = Self.longestStreak(days, calendar: calendar)
        let hasWholeSaga = owned.contains { saga, count in
            guard let total = totals[saga], total >= 2 else { return false }
            return count >= total
        }
        counts = [
            "first_reel": films.count,
            "centenary": films.count,
            "cinematheque": films.count,
            "archaeologist": preSeventies,
            "traveler": decades.count,
            "steel_heart": genres[28] ?? 0,
            "sleepless": genres[27] ?? 0,
            "panoramic": genres.values.count { $0 >= 10 },
            "marathon": streak,
            "ritual": streak,
            "signature": directors.values.max() ?? 0,
            "integral": hasWholeSaga ? 1 : 0,
            "night_owl": nightAdds,
        ]
    }

    /// Le serveur compte les jours et les heures à Paris, où que l'on soit.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        return calendar
    }

    private static func longestStreak(_ days: Set<Date>, calendar: Calendar) -> Int {
        var best = 0
        var run = 0
        var previous: Date?
        for day in days.sorted() {
            let follows = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } == day
            run = follows ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return best
    }
}
