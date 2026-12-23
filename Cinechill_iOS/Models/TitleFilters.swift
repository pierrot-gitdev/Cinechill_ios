//
//  TitleFilters.swift
//  Cinechill_iOS
//

import Foundation

/// Un genre proposé par la recherche.
///
/// TMDB n'a pas la même liste pour les films et pour les séries : les séries
/// regroupent action et aventure, science-fiction et fantastique. Chaque cas
/// porte donc son identifiant de film et son identifiant de série, et n'est
/// proposé que là où il en a un.
nonisolated enum SearchGenre: String, CaseIterable, Identifiable, Sendable {
    case action, adventure, actionAdventure, animation, comedy, drama, documentary, family
    case fantasy, war, warPolitics, history, horror, music, mystery, crime, romance
    case scienceFiction, scienceFictionFantasy, thriller, western

    var id: String { rawValue }

    /// L'identifiant TMDB dans ce format, ou rien s'il n'y existe pas.
    func tmdbID(for type: MediaType) -> Int? {
        switch type {
        case .movie: movieID
        case .tv: seriesID
        }
    }

    private var movieID: Int? {
        switch self {
        case .action: 28
        case .adventure: 12
        case .animation: 16
        case .comedy: 35
        case .drama: 18
        case .documentary: 99
        case .family: 10751
        case .fantasy: 14
        case .war: 10752
        case .history: 36
        case .horror: 27
        case .music: 10402
        case .mystery: 9648
        case .crime: 80
        case .romance: 10749
        case .scienceFiction: 878
        case .thriller: 53
        case .western: 37
        case .actionAdventure, .warPolitics, .scienceFictionFantasy: nil
        }
    }

    private var seriesID: Int? {
        switch self {
        case .actionAdventure: 10759
        case .animation: 16
        case .comedy: 35
        case .drama: 18
        case .documentary: 99
        case .family: 10751
        case .warPolitics: 10768
        case .mystery: 9648
        case .crime: 80
        case .scienceFictionFantasy: 10765
        case .western: 37
        case .action, .adventure, .fantasy, .war, .history, .horror, .music, .romance,
             .scienceFiction, .thriller: nil
        }
    }

    /// Nos mots, pas ceux de TMDB, qui traduit « Crime » par « Crime ».
    var title: String {
        switch self {
        case .action: String(localized: "Action", bundle: .app)
        case .adventure: String(localized: "Aventure", bundle: .app)
        case .actionAdventure: String(localized: "Action et aventure", bundle: .app)
        case .animation: String(localized: "Animation", bundle: .app)
        case .comedy: String(localized: "Comédie", bundle: .app)
        case .drama: String(localized: "Drame", bundle: .app)
        case .documentary: String(localized: "Documentaire", bundle: .app)
        case .family: String(localized: "Familial", bundle: .app)
        case .fantasy: String(localized: "Fantastique", bundle: .app)
        case .war: String(localized: "Guerre", bundle: .app)
        case .warPolitics: String(localized: "Guerre et politique", bundle: .app)
        case .history: String(localized: "Histoire", bundle: .app)
        case .horror: String(localized: "Horreur", bundle: .app)
        case .music: String(localized: "Musique", bundle: .app)
        case .mystery: String(localized: "Mystère", bundle: .app)
        case .crime: String(localized: "Policier", bundle: .app)
        case .romance: String(localized: "Romance", bundle: .app)
        case .scienceFiction: String(localized: "Science-fiction", bundle: .app)
        case .scienceFictionFantasy: String(localized: "Science-fiction et fantastique", bundle: .app)
        case .thriller: String(localized: "Thriller", bundle: .app)
        case .western: String(localized: "Western", bundle: .app)
        }
    }
}

/// Une période que l'écran propose d'un toucher : une décennie, ou tout ce qui
/// précède 1950.
nonisolated struct SearchPeriod: Identifiable, Hashable, Sendable {
    let years: ClosedRange<Int>

    var id: Int { years.lowerBound }

    var title: String {
        let start = years.lowerBound
        if start == Self.firstYear {
            return String(localized: "Avant 1950", bundle: .app)
        }
        // « Années 90 », mais « Années 2000 ». La chaîne reçoit le nombre déjà
        // écrit : `%lld` poserait un séparateur de milliers.
        let short = start < 2000 ? String(start % 100) : String(start)
        return String(localized: "Années \(short)", bundle: .app)
    }

    /// Les molettes ne remontent pas plus loin. Choisie en borne basse, cette
    /// année veut dire « et avant » : rien n'est envoyé au serveur.
    static let firstYear = 1900

    static var currentYear: Int {
        Calendar(identifier: .gregorian).component(.year, from: .now)
    }

    static var all: [SearchPeriod] {
        let current = currentYear
        let decades = stride(from: 1950, through: current, by: 10).map { start in
            SearchPeriod(years: start ... min(start + 9, current))
        }
        return [SearchPeriod(years: firstYear ... 1949)] + decades
    }
}

/// Un filtre de la recherche, dans l'ordre de l'écran.
nonisolated enum SearchFilterKind: String, CaseIterable, Identifiable, Sendable {
    case date
    case genre
    case country

    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: String(localized: "Date", bundle: .app)
        case .genre: String(localized: "Genre", bundle: .app)
        case .country: String(localized: "Pays", bundle: .app)
        }
    }
}

/// Ce qu'on sait d'un film dont on n'a plus le titre.
nonisolated struct TitleFilters: Hashable, Sendable {
    private(set) var years: ClosedRange<Int>?
    /// Le titre doit les avoir tous.
    private(set) var genres: [SearchGenre] = []
    /// Codes ISO 3166-1. Le titre vient de l'un d'eux.
    private(set) var countries: [String] = []

    var isEmpty: Bool { years == nil && genres.isEmpty && countries.isEmpty }

    func isSet(_ kind: SearchFilterKind) -> Bool {
        switch kind {
        case .date: years != nil
        case .genre: !genres.isEmpty
        case .country: !countries.isEmpty
        }
    }

    mutating func clear(_ kind: SearchFilterKind) {
        switch kind {
        case .date: years = nil
        case .genre: genres = []
        case .country: countries = []
        }
    }

    // MARK: - La date

    /// La plage entière ne filtre rien : elle vaut « pas de date ».
    mutating func setYears(_ range: ClosedRange<Int>) {
        let isWhole = range.lowerBound <= SearchPeriod.firstYear && range.upperBound >= SearchPeriod.currentYear
        years = isWhole ? nil : range
    }

    func covers(_ period: SearchPeriod) -> Bool {
        guard let years else { return false }
        return years.contains(period.years.lowerBound) && years.contains(period.years.upperBound)
    }

    /// Touche une période. Une voisine s'ajoute (« années 80 ou 90 »), une
    /// lointaine remplace, et une période déjà prise au bord se retire.
    ///
    /// Une plage réglée à la molette (1986 à 1993) ne s'étend pas : toucher une
    /// décennie repart d'elle.
    mutating func toggle(_ period: SearchPeriod) {
        let tapped = period.years
        let periods = SearchPeriod.all.map(\.years)
        guard let current = years,
              periods.contains(where: { $0.lowerBound == current.lowerBound }),
              periods.contains(where: { $0.upperBound == current.upperBound })
        else {
            setYears(tapped)
            return
        }
        if covers(period) {
            if tapped == current {
                years = nil
            } else if tapped.lowerBound == current.lowerBound {
                setYears(tapped.upperBound + 1 ... current.upperBound)
            } else if tapped.upperBound == current.upperBound {
                setYears(current.lowerBound ... tapped.lowerBound - 1)
            } else {
                setYears(tapped)
            }
        } else if tapped.upperBound + 1 == current.lowerBound {
            setYears(tapped.lowerBound ... current.upperBound)
        } else if current.upperBound + 1 == tapped.lowerBound {
            setYears(current.lowerBound ... tapped.upperBound)
        } else {
            setYears(tapped)
        }
    }

    // MARK: - Les genres et les pays

    mutating func toggle(_ genre: SearchGenre) {
        if let index = genres.firstIndex(of: genre) {
            genres.remove(at: index)
        } else {
            genres.append(genre)
        }
    }

    mutating func toggleCountry(_ code: String) {
        if let index = countries.firstIndex(of: code) {
            countries.remove(at: index)
        } else {
            countries.append(code)
        }
    }

    /// Retire les genres qui n'existent pas dans ce format.
    mutating func keepGenres(of type: MediaType) {
        genres.removeAll { $0.tmdbID(for: type) == nil }
    }

    // MARK: - Ce qu'on lit

    /// Ce que le filtre vaut, en deux mots : « Années 90 », « Policier + 1 ».
    func label(for kind: SearchFilterKind) -> String? {
        switch kind {
        case .date:
            guard let years else { return nil }
            if let period = SearchPeriod.all.first(where: { $0.years == years }) { return period.title }
            return years.lowerBound == years.upperBound
                ? String(years.lowerBound)
                : "\(years.lowerBound) – \(years.upperBound)"
        case .genre:
            return Self.label(genres.map(\.title))
        case .country:
            return Self.label(countries.map(SearchCountry.name))
        }
    }

    private static func label(_ names: [String]) -> String? {
        guard let first = names.first else { return nil }
        return names.count == 1 ? first : "\(first) + \(names.count - 1)"
    }

    /// Ce que le serveur attend. Les bornes extrêmes ne partent pas : « avant
    /// 1950 » prend aussi Méliès.
    func payload(for type: MediaType) -> [String: Any] {
        var out: [String: Any] = [:]
        if let years {
            if years.lowerBound > SearchPeriod.firstYear { out["yearFrom"] = years.lowerBound }
            out["yearTo"] = years.upperBound
        }
        let ids = genres.compactMap { $0.tmdbID(for: type) }
        if !ids.isEmpty { out["genres"] = ids }
        if !countries.isEmpty { out["countries"] = countries }
        return out
    }
}

/// Les pays proposés, nommés par le système dans la langue de l'app.
nonisolated enum SearchCountry {
    static let common = ["FR", "US", "GB", "KR", "JP", "IT", "ES", "DE", "BE", "CA"]

    private static let others = [
        "ZA", "DZ", "SA", "AR", "AU", "AT", "BD", "BA", "BR", "BG", "CL", "CN", "CO", "HR", "CU", "DK",
        "EG", "EE", "FI", "GE", "GR", "HK", "HU", "IN", "ID", "IR", "IE", "IS", "IL", "KZ", "LB", "LT",
        "LU", "LV", "MA", "MX", "NG", "NO", "NZ", "PK", "NL", "PE", "PH", "PL", "PT", "RO", "RU", "RS",
        "SN", "SG", "SK", "SI", "SE", "CH", "TW", "CZ", "TH", "TN", "TR", "UA", "UY", "VE", "VN",
    ]

    static func name(_ code: String) -> String {
        // Le système dit « R.A.S. chinoise de Hong Kong ».
        if code == "HK" { return "Hong Kong" }
        return AppLanguage.current.locale.localizedString(forRegionCode: code) ?? code
    }

    /// Les autres pays, par ordre alphabétique dans la langue de l'app.
    static var sortedOthers: [String] { sorted(others) }

    /// Ceux dont un mot commence par ce qui est tapé.
    static func matching(_ text: String) -> [String] { matching(text, in: common + others) }

    static func matching(_ text: String, in codes: [String]) -> [String] {
        let needle = fold(text.trimmingCharacters(in: .whitespaces))
        return sorted(codes).filter { code in
            let name = fold(name(code))
            return name.hasPrefix(needle)
                || name.split(whereSeparator: { " -".contains($0) }).contains { $0.hasPrefix(needle) }
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppLanguage.current.locale)
    }

    static func sorted(_ codes: [String]) -> [String] {
        let locale = AppLanguage.current.locale
        return codes.map { (code: $0, name: name($0)) }
            .sorted { $0.name.compare($1.name, options: [.diacriticInsensitive, .caseInsensitive], locale: locale) == .orderedAscending }
            .map(\.code)
    }
}
