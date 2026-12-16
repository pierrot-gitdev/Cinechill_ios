//
//  SearchScopeGuess.swift
//  Cinechill_iOS
//

import Foundation

/// Film ou série : ce que la personne cherche vraiment, quand elle tape un
/// titre sur l'autre portée.
///
/// On tape « Inception » sur Séries : TMDB y trouve deux séries que personne ne
/// connaît, et le film de Nolan attend sur l'onglet d'à côté. La notoriété
/// tranche, par le nombre de votes, pesé par la ressemblance du titre : « Dark »
/// tapé sur Séries ne doit pas partir vers « The Dark Knight », vingt fois plus
/// voté mais qui n'est pas ce qui a été écrit.
nonisolated enum SearchScopeGuess {
    /// Combien de fois l'autre format doit peser plus lourd. En dessous, les
    /// deux réponses sont plausibles et l'onglet choisi garde raison.
    private static let dominance = 5.0
    /// Un titre presque inconnu ne fait jamais changer d'onglet, même face à
    /// plus inconnu que lui.
    private static let minimumVotes = 50
    /// Un titre identique, et assez connu, de l'onglet choisi suffit : la série
    /// « Watchmen » existe, même si le film a six fois plus de votes.
    private static let knownVotes = 500

    /// Vrai si la recherche vise `other` plutôt que `current`.
    static func prefers(_ other: [MediaItem], over current: [MediaItem], query: String) -> Bool {
        guard !other.isEmpty else { return false }
        guard !current.isEmpty else { return true }

        let wanted = normalized(query)
        let isHere = current.contains { normalized($0.title) == wanted && ($0.voteCount ?? 0) >= knownVotes }
        guard !isHere else { return false }

        let candidates = other.filter { ($0.voteCount ?? 0) >= minimumVotes }
        guard let best = candidates.map({ weight($0, wanted) }).max() else { return false }
        let bestHere = current.map { weight($0, wanted) }.max() ?? 0
        return best >= bestHere * dominance
    }

    /// Vrai si ce qui est tapé est le nom d'un artiste plutôt qu'un titre :
    /// « Denis Villeneuve », « Scorsese ». Un titre connu qui commence pareil
    /// garde la main : « Carrie » est un film avant d'être une actrice.
    static func isArtist(_ artists: [ArtistResult], titles: [MediaItem], query: String) -> Bool {
        let wanted = normalized(query)
        guard wanted.count >= 4 else { return false }
        let isNamed = artists.contains { result in
            let name = normalized(result.artist.name)
            let matches = name == wanted
                || name.hasSuffix(" " + wanted)
                || (wanted.contains(" ") && name.hasPrefix(wanted))
            return matches && result.knownFor.contains { ($0.voteCount ?? 0) >= knownVotes }
        }
        return isNamed && !titles.contains {
            normalized($0.title).hasPrefix(wanted) && ($0.voteCount ?? 0) >= knownVotes
        }
    }

    private static func weight(_ item: MediaItem, _ wanted: String) -> Double {
        let title = normalized(item.title)
        let closeness: Double = if title == wanted { 4 } else if title.hasPrefix(wanted) { 2 } else { 1 }
        return Double(item.voteCount ?? 0) * closeness
    }

    /// Sans accents, sans casse, sans ponctuation : « wall-e » vaut « WALL·E ».
    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }
}
