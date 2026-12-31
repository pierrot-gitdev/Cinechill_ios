//
//  GalleryViewModel.swift
//  Cinechill_iOS
//

import Foundation
import SwiftUI

@Observable
@MainActor
final class GalleryViewModel: LibraryBrowsing {
    /// Toutes les affiches des rangées ont la même taille : le volume d'une
    /// bande se lit à son compte. Sur 375 pt, la cinquième se laisse deviner,
    /// et dit que la rangée continue.
    static let posterWidth: CGFloat = 78
    /// Nombre de genres nommés dans la signature avant l'agrégat « autres ».
    private static let namedGenreCount = 5

    var axis: GalleryAxis = .era {
        didSet { rebuild() }
    }

    var filters = LibraryFilterSet() {
        didSet { if filters != oldValue { rebuild() } }
    }

    /// Affiches en grille plutôt qu'en rangées.
    var isGrid = false

    /// Affiches par ligne dans la grille : le pincement les fait varier.
    static let gridColumns = 3 ... 5
    private(set) var columns = 3

    var isSearching = false
    var isSelecting = false
    var selection: Set<String> = []

    /// La galerie est-elle la mienne ? Celle d'un autre profil dit « sa
    /// décennie », pas « ta décennie ».
    private let isOwn: Bool

    init(isOwn: Bool = true, sagaLibrary: SagaLibrary = SagaLibrary()) {
        self.isOwn = isOwn
        self.sagaLibrary = sagaLibrary
    }

    private(set) var bands: [GalleryBand] = []
    private(set) var signature = GallerySignature.empty

    /// Tout ce qui est en galerie, et ce que les filtres en gardent.
    private var entries: [GalleryEntry] = []
    private var shown: [GalleryEntry] = []
    private var facts: [String: LibraryFacts] = [:]
    private var genreNames: [Int: String] = [:]
    /// Les sagas connues, avec leurs films. Vide dans la galerie d'un autre.
    private var knownSagas: [Int: Saga] = [:]
    private let sagaLibrary: SagaLibrary
    /// Les sagas de la galerie entière, sans tenir compte des filtres.
    private(set) var sagas: [GallerySaga] = []
    private(set) var isLoadingSagas = false
    private(set) var sagasFailed = false
    /// La langue des titres de bandes déjà écrits.
    private var language = AppLanguage.current

    func update(entries: [GalleryEntry], genreNames: [Int: String]) {
        guard entries != self.entries || genreNames != self.genreNames || language != AppLanguage.current
        else { return }
        self.entries = entries
        self.genreNames = genreNames
        language = AppLanguage.current
        facts = Dictionary(entries.map { ($0.id, makeFacts(of: $0)) }, uniquingKeysWith: { first, _ in first })
        selection.formIntersection(entries.map(\.id))
        rebuild()
    }

    // MARK: - Sagas

    /// Ce qui oblige à revoir les sagas : une nouvelle, ou une autre langue.
    struct SagaRequest: Hashable {
        let ids: Set<Int>
        let language: String
    }

    var sagaRequest: SagaRequest {
        SagaRequest(ids: Set(entries.compactMap(\.collectionId)), language: AppLanguage.current.tmdbTag)
    }

    var sagasToFinish: [GallerySaga] { sagas.filter(\.isWorthFinishing) }

    /// Une rangée telle qu'elle est maintenant : sa page reste ouverte pendant
    /// qu'on y ajoute ou qu'on en retire des titres. « Sagas à finir » en ouvre
    /// qui ne sont pas dans le rangement du moment.
    func band(id: String) -> GalleryBand? {
        bands.first { $0.id == id } ?? sagas.lazy.map(\.band).first { $0.id == id }
    }

    func loadSagas() async {
        let request = sagaRequest
        guard isOwn, !request.ids.isEmpty else {
            isLoadingSagas = false
            return
        }
        isLoadingSagas = true
        sagasFailed = false
        show(await sagaLibrary.stored(language: request.language))
        do {
            let loaded = try await sagaLibrary.refresh(request.ids, language: request.language)
            guard !Task.isCancelled else { return }
            show(loaded)
        } catch {
            // Une demande plus récente a pris la suite : à elle de conclure.
            guard !Task.isCancelled else { return }
            show(await sagaLibrary.stored(language: request.language))
            sagasFailed = true
        }
        isLoadingSagas = false
    }

    private func show(_ loaded: [Int: Saga]) {
        guard !Task.isCancelled, loaded != knownSagas else { return }
        knownSagas = loaded
        rebuild()
    }

    func setColumns(_ count: Int) {
        columns = min(max(count, Self.gridColumns.lowerBound), Self.gridColumns.upperBound)
    }

    /// Les entrées cochées, dans l'ordre de la galerie.
    var selectedEntries: [GalleryEntry] {
        entries.filter { selection.contains($0.id) }
    }

    // MARK: - Filtres

    private(set) var matchCount = 0

    var selectableIDs: [String] { bands.flatMap(\.entries).map(\.id) }

    var isFiltered: Bool { !filters.active.isEmpty }

    func clearFilters() { filters.clear() }

    private func makeFacts(of entry: GalleryEntry) -> LibraryFacts {
        var facts = LibraryFacts(title: entry.title, director: entry.director)
        facts.isSeries = entry.isSeason
        facts.isLoved = entry.isLoved
        facts.isRewatched = entry.isRewatched
        facts.isDisliked = entry.isDisliked
        facts.genreIDs = entry.genreIds
        facts.decade = releaseYear(of: entry).map { $0 / 10 * 10 }
        // Une soirée de série n'a pas de durée comparable à celle d'un film.
        facts.length = entry.isSeason ? nil : LengthBand(minutes: entry.runtime)
        return facts
    }

    var axisLabel: String { axis.label }

    var axisOptions: [LibraryOption] {
        GalleryAxis.allCases.map { value in
            LibraryOption(id: value.id, title: value.label, isOn: value == axis) { [weak self] in
                self?.axis = value
            }
        }
    }

    private var quickFilters: [(LibraryFilter, String)] {
        [
            (.loved, String(localized: "Coups de cœur", bundle: .app)),
            (.films, String(localized: "Films", bundle: .app)),
            (.series, String(localized: "Séries", bundle: .app)),
            (.rewatched, String(localized: "Vus plusieurs fois", bundle: .app)),
            (.disliked, String(localized: "Pas aimés", bundle: .app)),
        ]
    }

    /// Calculées au rangement et non à chaque dessin : elles repassent sur
    /// toute la galerie.
    private(set) var quickCounts: [LibraryFilter: Int] = [:]
    private var activeCounts: [LibraryFilter: Int] = [:]

    private func countQuickFilters() -> [LibraryFilter: Int] {
        Dictionary(uniqueKeysWithValues: quickFilters.map { filter, _ in
            (filter, entries.filter { entry in
                guard let facts = self.facts[entry.id] else { return false }
                return facts.satisfies(filter) && filters.matches(facts, ignoring: filter)
            }.titleCount)
        })
    }

    var quickOptions: [LibraryOption] {
        quickFilters.compactMap { filter, title in
            let count = quickCounts[filter] ?? 0
            guard count > 0 || filters.contains(filter) else { return nil }
            return option(filter, title, count: count)
        }
    }

    var activeOptions: [LibraryOption] {
        filters.active.compactMap { filter in
            // Le compte sur la puce : la barre des genres donne la part du genre
            // principal, et le filtre garde tous les films qui portent le genre.
            let count = activeCounts[filter]
            return switch filter {
            case .genre(let id):
                option(filter, genreNames[id] ?? String(localized: "Genre \(id)", bundle: .app), count: count)
            case .decade(let decade): option(filter, Self.decadeTitle(decade), count: count)
            case .length(let band): option(filter, band.title, count: count)
            default: nil
            }
        }
    }

    var filterSections: [LibraryFilterSection] {
        let present = facts.values
        let quick = quickFilters
            .filter { filter, _ in filters.contains(filter) || present.contains { $0.satisfies(filter) } }
            .map { filter, title in option(filter, title) }
        let genres = Set(present.flatMap(\.genreIDs)).union(filters.genres())
            .compactMap { id in genreNames[id].map { (id: id, name: $0) } }
            .sorted { $0.name < $1.name }
            .map { option(.genre($0.id), $0.name) }
        let decades = Set(present.compactMap(\.decade)).sorted(by: >)
            .map { option(.decade($0), Self.decadeTitle($0)) }
        let bands = Set(present.compactMap(\.length))
        let lengths = LengthBand.allCases.filter { bands.contains($0) }
            .map { option(.length($0), $0.title) }
        return [
            LibraryFilterSection(title: String(localized: "Montrer", bundle: .app), options: quick),
            LibraryFilterSection(title: String(localized: "Genre", bundle: .app), options: genres),
            LibraryFilterSection(title: String(localized: "Époque", bundle: .app), options: decades),
            LibraryFilterSection(title: String(localized: "Durée", bundle: .app), options: lengths),
        ].filter { !$0.options.isEmpty }
    }

    private static func decadeTitle(_ decade: Int) -> String {
        String(localized: "Années \(String(decade))", bundle: .app)
    }

    // MARK: - Construction

    private func rebuild() {
        shown = filters.isEmpty ? entries : entries.filter { entry in
            facts[entry.id].map { filters.matches($0) } ?? false
        }
        matchCount = shown.titleCount
        sagas = knownSagas.isEmpty ? [] : GallerySaga.all(in: entries, sagas: knownSagas)
        quickCounts = isOwn ? countQuickFilters() : [:]
        activeCounts = Dictionary(filters.active.map { filter in
            (filter, shown.filter { facts[$0.id]?.satisfies(filter) == true }.titleCount)
        }, uniquingKeysWith: { first, _ in first })
        bands = buildBands()
        signature = buildSignature()
    }

    private func buildBands() -> [GalleryBand] {
        guard !shown.isEmpty else { return [] }

        let raw: [GalleryBand]
        switch axis {
        case .era: raw = bandsByEra()
        case .genre: raw = bandsByGenre()
        case .added: raw = bandsByMonthAdded()
        case .rating: raw = bandsByRating()
        case .director: raw = bandsByDirector()
        case .saga: raw = bandsBySaga()
        }

        // Seule la bande dominante est annotée — au-delà, l'annotation cesse
        // d'être une information pour devenir du bruit.
        // Et seulement sur la galerie entière : parmi les seuls coups de cœur,
        // « ta décennie » serait faux.
        guard filters.isEmpty, let dominant = raw.max(by: { $0.count < $1.count }), raw.count > 1 else {
            return raw
        }
        return raw.map { band in
            guard band.id == dominant.id, let note = dominantNote else { return band }
            return GalleryBand(id: band.id, title: band.title, subtitle: note, entries: band.entries)
        }
    }

    private var dominantNote: String? {
        guard isOwn else {
            return switch axis {
            case .era: String(localized: "sa décennie", bundle: .app)
            case .genre: String(localized: "son genre le plus vu", bundle: .app)
            case .added: String(localized: "son meilleur mois", bundle: .app)
            case .rating, .director, .saga: nil
            }
        }
        return switch axis {
        case .era: String(localized: "ta décennie", bundle: .app)
        case .genre: String(localized: "ton genre le plus vu", bundle: .app)
        case .added: String(localized: "ton meilleur mois", bundle: .app)
        case .rating, .director, .saga: nil
        }
    }

    private func bandsByEra() -> [GalleryBand] {
        var byDecade: [Int: [GalleryEntry]] = [:]
        var unknown: [GalleryEntry] = []

        for entry in shown {
            if let year = releaseYear(of: entry) {
                byDecade[year / 10 * 10, default: []].append(entry)
            } else {
                unknown.append(entry)
            }
        }

        var result: [GalleryBand] = []
        for decade in byDecade.keys.sorted(by: >) {
            let items: [GalleryEntry] = byDecade[decade] ?? []
            let sorted: [GalleryEntry] = items.sorted { lhs, rhs in
                let left: Int = releaseYear(of: lhs) ?? 0
                let right: Int = releaseYear(of: rhs) ?? 0
                return left > right
            }
            result.append(
                GalleryBand(id: "era-\(decade)", title: String(decade), subtitle: nil, entries: sorted)
            )
        }

        if !unknown.isEmpty {
            result.append(GalleryBand(id: "era-unknown", title: String(localized: "Sans date", bundle: .app), subtitle: nil, entries: unknown))
        }
        return result
    }

    private func bandsByGenre() -> [GalleryBand] {
        // Un genre coché d'abord : sinon « Comédie » rangerait sous « Romance »
        // la moitié de ce qu'elle a trouvé.
        let chosen = filters.genres()
        var byGenre: [Int: [GalleryEntry]] = [:]
        var unknown: [GalleryEntry] = []

        for entry in shown {
            if let genreID = entry.genreIds.first(where: { chosen.contains($0) }) ?? primaryGenreID(of: entry) {
                byGenre[genreID, default: []].append(entry)
            } else {
                unknown.append(entry)
            }
        }

        var result: [GalleryBand] = []
        for (genreID, items) in byGenre {
            let title: String = genreNames[genreID] ?? String(localized: "Genre \(genreID)", bundle: .app)
            let sorted: [GalleryEntry] = items.sorted { $0.addedAt > $1.addedAt }
            result.append(
                GalleryBand(id: "genre-\(genreID)", title: title, subtitle: nil, entries: sorted)
            )
        }

        result.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.title < rhs.title
        }

        if !unknown.isEmpty {
            result.append(GalleryBand(id: "genre-none", title: String(localized: "Sans genre", bundle: .app), subtitle: nil, entries: unknown))
        }
        return result
    }

    private func bandsByMonthAdded() -> [GalleryBand] {
        let calendar = Calendar.current
        // Clé `année × 100 + mois` : un entier se trie et se compare bien plus
        // simplement qu'un `DateComponents`, et l'ordre reste chronologique.
        var byMonth: [Int: [GalleryEntry]] = [:]
        // Une date d'ajout absente (`distantPast`) n'est pas « janvier de l'an 1 ».
        var undated: [GalleryEntry] = []

        for entry in shown {
            guard entry.addedAt.timeIntervalSince1970 > 0 else {
                undated.append(entry)
                continue
            }
            let components = calendar.dateComponents([.year, .month], from: entry.addedAt)
            let year: Int = components.year ?? 0
            let month: Int = components.month ?? 0
            byMonth[year * 100 + month, default: []].append(entry)
        }

        var result: [GalleryBand] = []
        for key in byMonth.keys.sorted(by: >) {
            let items: [GalleryEntry] = byMonth[key] ?? []
            let sorted: [GalleryEntry] = items.sorted { $0.addedAt > $1.addedAt }
            result.append(
                GalleryBand(
                    id: "added-\(key)",
                    title: Self.monthTitle(year: key / 100, month: key % 100),
                    subtitle: nil,
                    entries: sorted
                )
            )
        }
        if !undated.isEmpty {
            result.append(GalleryBand(
                id: "added-unknown",
                title: String(localized: "Sans date", bundle: .app),
                subtitle: nil,
                entries: undated
            ))
        }
        return result
    }

    private func bandsByRating() -> [GalleryBand] {
        let byBand = Dictionary(grouping: shown) { RatingBand(rating: $0.voteAverage) }
        return RatingBand.allCases.compactMap { band in
            byBand[band].map { items in
                GalleryBand(
                    id: "rating-\(band.rawValue)",
                    title: band.title,
                    subtitle: nil,
                    entries: items.sorted { ($0.voteAverage ?? 0) > ($1.voteAverage ?? 0) }
                )
            }
        }
    }

    /// Une rangée par réalisateur dont tu as vu deux films. Les autres vont
    /// ensemble : cent rangées d'une affiche ne se parcourent pas.
    private func bandsByDirector() -> [GalleryBand] {
        var byDirector: [String: [GalleryEntry]] = [:]
        var unknown: [GalleryEntry] = []
        var seasons: [GalleryEntry] = []
        for entry in shown {
            if entry.isSeason {
                seasons.append(entry)
            } else if let director = entry.director, !director.isEmpty {
                byDirector[director, default: []].append(entry)
            } else {
                unknown.append(entry)
            }
        }

        var result: [GalleryBand] = []
        var single: [GalleryEntry] = []
        for (director, films) in byDirector {
            guard films.count > 1 else {
                single += films
                continue
            }
            result.append(GalleryBand(
                id: "director-\(director)", title: director, subtitle: nil,
                entries: films.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
            ))
        }
        result.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }

        let rest: [(String, String, [GalleryEntry])] = [
            ("director-single", String(localized: "Un seul film vu", bundle: .app), single),
            ("director-series", String(localized: "Séries", bundle: .app), seasons),
            ("director-unknown", String(localized: "Réalisateur inconnu", bundle: .app), unknown),
        ]
        return result + rest.filter { !$0.2.isEmpty }.map { id, title, entries in
            GalleryBand(id: id, title: title, subtitle: nil, entries: entries.sorted { $0.addedAt > $1.addedAt })
        }
    }

    /// Les films hors saga n'y sont pas. Ceux qui manquent ne se montrent que
    /// sur la galerie entière : parmi les seuls coups de cœur, un film vu mais
    /// pas aimé passerait pour un manque.
    private func bandsBySaga() -> [GalleryBand] {
        guard !filters.isEmpty else { return sagas.map(\.band) }
        let kept = Set(shown.map(\.id))
        return sagas.compactMap { saga in
            let seen = saga.seen.filter { kept.contains($0.id) }
            guard !seen.isEmpty else { return nil }
            return GalleryBand(id: "saga-\(saga.id)", title: saga.name, subtitle: nil, entries: seen)
        }
    }

    // MARK: - Signature

    private func buildSignature() -> GallerySignature {
        guard !entries.isEmpty else { return .empty }

        let calendar = Calendar.current
        let now = Date()
        let addedThisMonth = entries.filter {
            calendar.isDate($0.addedAt, equalTo: now, toGranularity: .month)
        }.titleCount

        // Les parts sont calculées sur le genre principal, pas sur tous les
        // genres : c'est la seule façon d'obtenir une barre qui somme à 100 %.
        var counts: [Int: Int] = [:]
        var countedSeries: Set<Int> = []
        for entry in entries {
            // Une série pèse une fois, comme dans le total.
            if entry.isSeason, !countedSeries.insert(entry.tmdbId).inserted { continue }
            guard let genreID = primaryGenreID(of: entry) else { continue }
            counts[genreID, default: 0] += 1
        }

        let seasonEntries = entries.filter(\.isSeason)
        let films = entries.count - seasonEntries.count
        let series = Set(seasonEntries.map(\.tmdbId)).count

        let total = Double(counts.values.reduce(0, +))
        guard total > 0 else {
            return GallerySignature(
                total: films + series, addedThisMonth: addedThisMonth, shares: [],
                films: films, seasons: seasonEntries.count, series: series
            )
        }

        let ranked = counts.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
        }

        var shares = ranked.prefix(Self.namedGenreCount).enumerated().map { index, pair in
            GenreShare(
                id: pair.key,
                name: genreNames[pair.key] ?? String(localized: "Genre \(pair.key)", bundle: .app),
                share: Double(pair.value) / total,
                colorIndex: index
            )
        }

        let remainder = ranked.dropFirst(Self.namedGenreCount).map(\.value).reduce(0, +)
        if remainder > 0 {
            shares.append(
                GenreShare(id: -1, name: String(localized: "Autres", bundle: .app), share: Double(remainder) / total, colorIndex: -1)
            )
        }

        return GallerySignature(
            total: films + series,
            addedThisMonth: addedThisMonth,
            shares: shares,
            films: films,
            seasons: seasonEntries.count,
            series: series
        )
    }

    // MARK: - Helpers

    private func releaseYear(of entry: GalleryEntry) -> Int? {
        guard let releaseDate = entry.releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }

    /// Un film compte pour un seul genre — celui que TMDB liste en premier.
    /// Le compter dans chacun de ses genres gonflerait les totaux et rendrait
    /// la barre de parts fausse.
    private func primaryGenreID(of entry: GalleryEntry) -> Int? {
        entry.genreIds.first { genreNames[$0] != nil } ?? entry.genreIds.first
    }

    private static func monthTitle(year: Int, month: Int) -> String {
        var components = DateComponents()
        components.year = year
        components.month = month
        guard let date = Calendar.current.date(from: components) else { return "—" }

        // Le nom du mois suit la langue choisie dans l'app, pas celle de
        // l'appareil : un iPhone en français avec l'app en anglais lisait
        // « Août 2026 ».
        let locale = AppLanguage.current.locale
        return date
            .formatted(.dateTime.month(.wide).year().locale(locale))
            .capitalized(with: locale)
    }
}
