//
//  GallerySaga.swift
//  Cinechill_iOS
//

import Foundation

/// Une saga dont tu as vu au moins un film : ceux que tu as, ceux qui manquent.
struct GallerySaga: Identifiable, Hashable {
    let id: Int
    let name: String
    /// Dans l'ordre des sorties, comme `missing`.
    let seen: [GalleryEntry]
    /// Les films qu'on peut déjà voir chez soi. Une suite annoncée ou encore
    /// en salle ne manque pas : elle rendrait la saga impossible à finir.
    let missing: [SagaPart]

    var total: Int { seen.count + missing.count }

    /// De quoi la proposer en haut de la galerie. Un seul film vu sur
    /// vingt-six ne dit pas qu'on en a commencé la série, et une saga dont un
    /// film a déplu n'a pas à être finie.
    var isWorthFinishing: Bool {
        guard !missing.isEmpty, !seen.contains(where: \.isDisliked) else { return false }
        return seen.count > 1 || missing.count == 1
    }

    var seenText: String {
        seen.count == 1
            ? String(localized: "1 film vu sur \(total)", bundle: .app)
            : String(localized: "\(seen.count) films vus sur \(total)", bundle: .app)
    }

    /// La saga en rangée, avec ses manques au bout.
    var band: GalleryBand {
        GalleryBand(id: "saga-\(id)", title: name, subtitle: nil, entries: seen, missing: missing)
    }

    /// Les sagas de la galerie, celles à finir d'abord et la plus proche du but
    /// en tête.
    static func all(in films: [GalleryEntry], sagas: [Int: Saga]) -> [GallerySaga] {
        // Un film rangé à l'instant n'a pas encore sa saga : le serveur l'écrit
        // juste après. La liste des films de la saga le dit déjà.
        var sagaOfFilm: [Int: Int] = [:]
        for saga in sagas.values {
            for part in saga.parts { sagaOfFilm[part.tmdbId] = saga.id }
        }
        var seen: [Int: [GalleryEntry]] = [:]
        for film in films where !film.isSeason {
            guard let id = film.collectionId ?? sagaOfFilm[film.tmdbId] else { continue }
            seen[id, default: []].append(film)
        }

        return seen.compactMap { id, films -> GallerySaga? in
            guard let saga = sagas[id] else { return nil }
            let owned = Set(films.map(\.tmdbId))
            let found = GallerySaga(
                id: id,
                name: saga.displayName,
                seen: films.sorted { ($0.releaseDate ?? "9999") < ($1.releaseDate ?? "9999") },
                missing: saga.parts.filter { !owned.contains($0.tmdbId) }
            )
            // Un premier film dont la suite n'est pas sortie n'est pas une saga.
            return found.total > 1 ? found : nil
        }
        .sorted { lhs, rhs in
            if lhs.isWorthFinishing != rhs.isWorthFinishing { return lhs.isWorthFinishing }
            if lhs.missing.isEmpty != rhs.missing.isEmpty { return rhs.missing.isEmpty }
            if lhs.missing.count != rhs.missing.count { return lhs.missing.count < rhs.missing.count }
            if lhs.seen.count != rhs.seen.count { return lhs.seen.count > rhs.seen.count }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
