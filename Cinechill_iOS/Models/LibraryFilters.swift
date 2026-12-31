//
//  LibraryFilters.swift
//  Cinechill_iOS
//

import Foundation

// Ce que la watchlist et la galerie partagent : les mêmes filtres, les mêmes
// tranches, la même recherche. Les deux écrans se parcourent pareil, ils ne
// doivent pas compter différemment.

/// Une tranche de durée, pour ranger et pour filtrer.
enum LengthBand: Int, CaseIterable, Hashable {
    case upTo90, upTo120, upTo150, longer, unknown

    init(minutes: Int?) {
        switch minutes ?? 0 {
        case ...0: self = .unknown
        case ...90: self = .upTo90
        case ...120: self = .upTo120
        case ...150: self = .upTo150
        default: self = .longer
        }
    }

    var title: String {
        switch self {
        case .upTo90: String(localized: "Moins de 1 h 30", bundle: .app)
        case .upTo120: String(localized: "De 1 h 30 à 2 h", bundle: .app)
        case .upTo150: String(localized: "De 2 h à 2 h 30", bundle: .app)
        case .longer: String(localized: "Plus de 2 h 30", bundle: .app)
        case .unknown: String(localized: "Durée inconnue", bundle: .app)
        }
    }
}

/// Une tranche de note.
enum RatingBand: Int, CaseIterable, Hashable {
    case nine, eight, seven, six, lower, unrated

    init(rating: Double?) {
        // 0 est l'absence de note de TMDB, pas une mauvaise note.
        guard let rating, rating > 0 else { self = .unrated; return }
        switch rating {
        case 9...: self = .nine
        case 8...: self = .eight
        case 7...: self = .seven
        case 6...: self = .six
        default: self = .lower
        }
    }

    var title: String {
        switch self {
        case .nine: String(localized: "9 et plus", bundle: .app)
        case .eight: "8 – 9"
        case .seven: "7 – 8"
        case .six: "6 – 7"
        case .lower: String(localized: "Moins de 6", bundle: .app)
        case .unrated: String(localized: "Non noté", bundle: .app)
        }
    }
}

enum LibraryFilter: Hashable {
    // Les puces directes. Elles se cumulent.
    case onMyPlatforms, films, series, fromFriends, toRewatch
    case loved, rewatched, disliked
    // Les choix de la feuille. Deux genres cochés : l'un ou l'autre.
    case genre(Int), platform(Int), decade(Int), length(LengthBand)

    enum Family: Hashable { case genre, platform, decade, length }

    /// `nil` pour une puce directe.
    var family: Family? {
        switch self {
        case .genre: .genre
        case .platform: .platform
        case .decade: .decade
        case .length: .length
        default: nil
        }
    }

    /// Un titre est un film ou une série : l'un chasse l'autre.
    var opposite: LibraryFilter? {
        switch self {
        case .films: .series
        case .series: .films
        default: nil
        }
    }
}

/// Ce que les filtres lisent d'un titre, préparé une fois quand la liste bouge :
/// la recherche repasse sur tous les titres à chaque lettre.
struct LibraryFacts {
    let searchText: String
    var isSeries = false
    var isOnMyPlatforms = false
    var isFromFriend = false
    var isToRewatch = false
    var isLoved = false
    var isRewatched = false
    var isDisliked = false
    var genreIDs: [Int] = []
    var platformIDs: [Int] = []
    var decade: Int?
    var length: LengthBand?

    /// Le réalisateur se cherche comme le titre. Un retour à la ligne les
    /// sépare : aucune recherche ne se pose à cheval sur les deux.
    init(title: String, director: String? = nil) {
        searchText = Self.normalized(title) + (director.map { "\n" + Self.normalized($0) } ?? "")
    }

    /// Sans accents, sans majuscules, et « coeur » trouve « cœur ».
    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
    }

    func satisfies(_ filter: LibraryFilter) -> Bool {
        switch filter {
        case .onMyPlatforms: isOnMyPlatforms
        case .films: !isSeries
        case .series: isSeries
        case .fromFriends: isFromFriend
        case .toRewatch: isToRewatch
        case .loved: isLoved
        case .rewatched: isRewatched
        case .disliked: isDisliked
        case .genre(let id): genreIDs.contains(id)
        case .platform(let id): platformIDs.contains(id)
        case .decade(let value): decade == value
        case .length(let band): length == band
        }
    }
}

struct LibraryFilterSet: Equatable {
    /// Dans l'ordre où ils ont été posés : les puces ne changent pas de place.
    private(set) var active: [LibraryFilter] = []
    var query = "" {
        didSet { needle = LibraryFacts.normalized(query) }
    }
    private var needle = ""

    /// La recherche porte sur quelque chose : des espaces seuls ne comptent pas.
    var isSearching: Bool { !needle.isEmpty }
    var isEmpty: Bool { active.isEmpty && !isSearching }

    func contains(_ filter: LibraryFilter) -> Bool { active.contains(filter) }

    /// Les choix faits dans une famille.
    func genres() -> Set<Int> {
        Set(active.compactMap { if case .genre(let id) = $0 { id } else { nil } })
    }

    mutating func toggle(_ filter: LibraryFilter) {
        if let index = active.firstIndex(of: filter) {
            active.remove(at: index)
        } else {
            active.removeAll { $0 == filter.opposite }
            active.append(filter)
        }
    }

    /// Un seul genre à la fois : la barre de la galerie passe de l'un à l'autre.
    mutating func toggleOnly(genre id: Int) {
        let wasOn = genres() == [id]
        active.removeAll { $0.family == .genre }
        if !wasOn { active.append(.genre(id)) }
    }

    mutating func clear() {
        active = []
        query = ""
    }

    /// - Parameter ignored: une puce à compter comme si elle n'était pas posée,
    ///   pour écrire à côté d'elle ce qu'elle donnerait.
    func matches(_ facts: LibraryFacts, ignoring ignored: LibraryFilter? = nil) -> Bool {
        if !needle.isEmpty, !facts.searchText.contains(needle) { return false }
        var families: [LibraryFilter.Family: Bool] = [:]
        for filter in active where filter != ignored && filter != ignored?.opposite {
            let fits = facts.satisfies(filter)
            if let family = filter.family {
                families[family] = (families[family] ?? false) || fits
            } else if !fits {
                return false
            }
        }
        return families.values.allSatisfy { $0 }
    }
}

/// Une puce ou une ligne à choisir, telle que l'écran la dessine.
struct LibraryOption: Identifiable {
    let id: String
    let title: String
    var count: Int?
    var logoURL: URL?
    let isOn: Bool
    let toggle: () -> Void
}

struct LibraryFilterSection: Identifiable {
    var id: String { title }
    let title: String
    let options: [LibraryOption]
}

/// Ce que la barre d'outils et ses feuilles attendent d'un des deux modèles.
@MainActor
protocol LibraryBrowsing: AnyObject, Observable {
    var filters: LibraryFilterSet { get set }
    var isGrid: Bool { get set }
    var isSearching: Bool { get set }
    var isSelecting: Bool { get set }
    var selection: Set<String> { get set }

    var axisLabel: String { get }
    var axisOptions: [LibraryOption] { get }
    /// Les puces directes, avec ce que chacune donnerait.
    var quickOptions: [LibraryOption] { get }
    /// Ce qui est posé depuis la feuille : une puce chacun, pour l'enlever.
    var activeOptions: [LibraryOption] { get }
    var filterSections: [LibraryFilterSection] { get }
    /// Des titres : trois saisons d'une série n'en font qu'un.
    var matchCount: Int { get }
    var isFiltered: Bool { get }
    /// Ce que « Tout sélectionner » coche : ce qui est à l'écran, filtres
    /// compris.
    var selectableIDs: [String] { get }

    func clearFilters()
}

extension LibraryBrowsing {
    func stopSearching() {
        isSearching = false
        filters.query = ""
    }

    func stopSelecting() {
        isSelecting = false
        selection = []
    }

    var isEverythingSelected: Bool {
        !selection.isEmpty && selection.isSuperset(of: selectableIDs)
    }

    func toggleEverything() {
        selection = isEverythingSelected ? [] : Set(selectableIDs)
    }

    /// Ce qui n'a pas pu être enregistré se recoche, prêt à réessayer.
    func reselect(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        isSelecting = true
        selection.formUnion(ids)
    }

    /// Tout ou rien : l'affiche d'une série coche ensemble les saisons qu'elle
    /// réunit.
    func toggleSelection(_ ids: [String]) {
        if selection.isSuperset(of: ids) {
            selection.subtract(ids)
        } else {
            selection.formUnion(ids)
        }
    }

    func option(
        _ filter: LibraryFilter, _ title: String, count: Int? = nil, logoURL: URL? = nil
    ) -> LibraryOption {
        LibraryOption(
            id: "\(filter)", title: title, count: count, logoURL: logoURL,
            isOn: filters.contains(filter)
        ) { [weak self] in
            self?.filters.toggle(filter)
        }
    }
}
