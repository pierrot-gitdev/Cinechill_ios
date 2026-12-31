//
//  WatchlistArranger.swift
//  Cinechill_iOS
//

import Foundation

/// Range la watchlist en groupes et choisit le film de ce soir.
///
/// Des entrées, une date, un résultat : rien n'est lu ni gardé ici. Le modèle
/// de vue tient l'état, ce type ne fait que décider, et les règles se vérifient
/// avec la date qu'on veut.
struct WatchlistArranger {
    struct Arrangement: Equatable {
        var groups: [WatchlistGroup] = []
        var tonight: TonightPick?
        var tonightHasAlternative = false
        var hiddenByBudget = 0
        /// Tous les films avaient été écartés : la proposition repart du début.
        var restartsRound = false
    }

    /// Au-delà, sans échéance, un film n'est plus une intention mais un remords.
    private static let dormantAfterDays = 90

    let budget: TimeBudget
    let preferredProviderIDs: Set<Int>
    let platformNames: [Int: String]
    var genreNames: [Int: String] = [:]
    var axis: WatchlistAxis = .priority
    /// Les genres cochés : un film s'y range d'abord, avant son genre principal.
    var chosenGenres: Set<Int> = []
    let now: Date
    var calendar: Calendar = .current

    /// - Parameter promotesTonight: faux pendant une recherche ou un tri : il
    ///   n'y a pas de carte, et son film doit se retrouver dans la liste.
    func arrange(
        _ items: [WatchlistItem], rejected: Set<String> = [], promotesTonight: Bool = true
    ) -> Arrangement {
        let withinBudget = items.filter(fitsBudget)
        var result = Arrangement()
        result.hiddenByBudget = items.count - withinBudget.count

        if promotesTonight {
            pickTonight(from: withinBudget, rejected: rejected, into: &result)
        }
        // La carte du soir est la ligne promue de son film : elle ne se
        // répète pas plus bas dans les groupes.
        let tonightID = result.tonight?.item.id
        let listed = withinBudget.filter { $0.id != tonightID }
        result.groups = switch axis {
        case .priority: groups(for: listed)
        case .platform: byPlatform(listed)
        case .genre: byGenre(listed)
        case .length: byLength(listed)
        case .rating: byRating(listed)
        }
        return result
    }

    private func expiry(of item: WatchlistItem) -> WatchlistExpiry? {
        item.expiry(now: now, calendar: calendar)
    }

    private func isLeaving(_ item: WatchlistItem) -> Bool {
        expiry(of: item)?.isSoon == true
    }

    // MARK: - Groupes

    private func groups(for listed: [WatchlistItem]) -> [WatchlistGroup] {
        // Ce qui part bientôt passe avant tout : l'urgence l'emporte sur la
        // provenance, que la ligne continue de dire.
        let leaving = listed.filter(isLeaving)
        let staying = listed.filter { !isLeaving($0) }

        // Ce qui vient d'un ami sort du groupement par disponibilité tant que
        // le film n'a pas été vu : la provenance prime sur la plateforme, et
        // mélanger les deux axes rendrait les deux illisibles.
        let recommended = staying.filter { $0.entry.isRecommended }
        // Ce qui vient d'une vidéo suit la même règle, un cran en dessous :
        // un film recommandé par un ami et vu sur TikTok reste chez les amis.
        let social = staying.filter { !$0.entry.isRecommended && $0.entry.isFromSocial }
        let others = staying.filter { !$0.entry.isRecommended && !$0.entry.isFromSocial }
        // Une saison qui attend son épisode passe avant tout le reste du
        // rangement par disponibilité, y compris l'ancienneté : la saison 3
        // annoncée pour janvier n'a rien d'un remords, elle attend sa date.
        let awaiting = others.filter(\.isAwaitingEpisode)
        let rest = others.filter { !$0.isAwaitingEpisode }

        let cutoff = now.addingTimeInterval(-Double(Self.dormantAfterDays) * 86400)
        let isDormant = { (item: WatchlistItem) in
            item.entry.expiresAt == nil && item.entry.addedAt < cutoff
        }
        let dormant = rest.filter(isDormant)
        let recent = rest.filter { !isDormant($0) }

        let hasPlatforms = !preferredProviderIDs.isEmpty
        let undeclared = hasPlatforms ? [] : recent
        let available = hasPlatforms ? recent.filter { $0.isAvailable(on: preferredProviderIDs) } : []
        let notMine = hasPlatforms ? recent.filter { !$0.isAvailable(on: preferredProviderIDs) } : []
        let elsewhere = notMine.filter(\.knowsProviders)
        let unread = notMine.filter { !$0.knowsProviders }

        return [
            WatchlistGroup(kind: .leaving, items: leaving.sorted(by: soonestFirst)),
            WatchlistGroup(kind: .recommended, items: recommended.sorted(by: newestRecommendationFirst)),
            WatchlistGroup(kind: .social, items: social.sorted(by: newestSocialFirst)),
            WatchlistGroup(kind: .undeclared, items: undeclared.sorted(by: newestFirst)),
            WatchlistGroup(kind: .available, items: available.sorted(by: newestFirst)),
            WatchlistGroup(kind: .elsewhere, items: elsewhere.sorted(by: newestFirst)),
            WatchlistGroup(kind: .unread, items: unread.sorted(by: newestFirst)),
            // La date la plus proche d'abord : c'est ce qui sortira en premier.
            WatchlistGroup(kind: .awaiting, items: awaiting.sorted {
                ($0.nextAirDate ?? "9999") < ($1.nextAirDate ?? "9999")
            }),
            // Les plus anciens d'abord : ce sont eux qu'il faut trancher.
            WatchlistGroup(kind: .dormant, items: dormant.sorted { $0.entry.addedAt < $1.entry.addedAt }),
        ].filter { !$0.items.isEmpty }
    }

    // MARK: - Les autres rangements

    /// Un film une seule fois : chez toi d'abord, sinon sur la première
    /// plateforme connue.
    private func byPlatform(_ listed: [WatchlistItem]) -> [WatchlistGroup] {
        let byID = Dictionary(grouping: listed) { item -> Int? in
            item.providerIDs.first { preferredProviderIDs.contains($0) && platformNames[$0] != nil }
                ?? item.providerIDs.first { platformNames[$0] != nil }
        }
        let known = byID
            .compactMap { id, items in id.map { (id: $0, items: items) } }
            .sorted { lhs, rhs in
                let mine = (preferredProviderIDs.contains(lhs.id), preferredProviderIDs.contains(rhs.id))
                if mine.0 != mine.1 { return mine.0 }
                if lhs.items.count != rhs.items.count { return lhs.items.count > rhs.items.count }
                return (platformNames[lhs.id] ?? "") < (platformNames[rhs.id] ?? "")
            }
            .map { WatchlistGroup(
                id: "platform-\($0.id)", title: platformNames[$0.id] ?? "", items: $0.items.sorted(by: newestFirst)
            ) }
        let unnamed = byID[nil] ?? []
        let other = WatchlistGroup(
            id: "platform-other", title: String(localized: "Sur d'autres plateformes", bundle: .app),
            items: unnamed.filter { !$0.providerIDs.isEmpty }.sorted(by: newestFirst)
        )
        let nowhere = WatchlistGroup(
            id: "platform-none", title: String(localized: "Sur aucune plateforme", bundle: .app),
            items: unnamed.filter { $0.providerIDs.isEmpty && $0.knowsProviders }.sorted(by: newestFirst)
        )
        let unread = WatchlistGroup(
            id: "platform-unread", title: WatchlistGroup.title(of: .unread),
            items: unnamed.filter { $0.providerIDs.isEmpty && !$0.knowsProviders }.sorted(by: newestFirst)
        )
        return known + [other, nowhere, unread].filter { !$0.items.isEmpty }
    }

    private func byGenre(_ listed: [WatchlistItem]) -> [WatchlistGroup] {
        let byID = Dictionary(grouping: listed) { item -> Int? in
            item.entry.genreIds.first { chosenGenres.contains($0) && genreNames[$0] != nil }
                ?? item.entry.genreIds.first { genreNames[$0] != nil }
        }
        let named = byID
            .compactMap { id, items -> WatchlistGroup? in
                guard let id, let name = genreNames[id] else { return nil }
                return WatchlistGroup(id: "genre-\(id)", title: name, items: items.sorted(by: newestFirst))
            }
            .sorted { lhs, rhs in
                lhs.items.count == rhs.items.count ? lhs.title < rhs.title : lhs.items.count > rhs.items.count
            }
        guard let unnamed = byID[nil] else { return named }
        return named + [WatchlistGroup(
            id: "genre-none", title: String(localized: "Sans genre", bundle: .app), items: unnamed.sorted(by: newestFirst)
        )]
    }

    /// Du plus court au plus long.
    private func byLength(_ listed: [WatchlistItem]) -> [WatchlistGroup] {
        let byBand = Dictionary(grouping: listed) { LengthBand(minutes: $0.runtimeMinutes) }
        return LengthBand.allCases.compactMap { band in
            byBand[band].map { items in
                WatchlistGroup(id: "length-\(band.rawValue)", title: band.title, items: items.sorted {
                    ($0.runtimeMinutes ?? 0) < ($1.runtimeMinutes ?? 0)
                })
            }
        }
    }

    private func byRating(_ listed: [WatchlistItem]) -> [WatchlistGroup] {
        let byBand = Dictionary(grouping: listed) { RatingBand(rating: $0.entry.voteAverage) }
        return RatingBand.allCases.compactMap { band in
            byBand[band].map { items in
                WatchlistGroup(id: "rating-\(band.rawValue)", title: band.title, items: items.sorted {
                    ($0.entry.voteAverage ?? 0) > ($1.entry.voteAverage ?? 0)
                })
            }
        }
    }

    /// Une durée inconnue ne fait jamais disparaître un film : on ne peut pas
    /// affirmer qu'il dépasse le budget.
    private func fitsBudget(_ item: WatchlistItem) -> Bool {
        guard let limit = budget.maxMinutes, let runtime = item.runtimeMinutes else { return true }
        return runtime <= limit
    }

    /// Par jour restant, comme la ligne l'écrit ; le même jour, le plus ancien
    /// d'abord.
    private func soonestFirst(_ lhs: WatchlistItem, _ rhs: WatchlistItem) -> Bool {
        let left = expiry(of: lhs)?.daysLeft ?? .max
        let right = expiry(of: rhs)?.daysLeft ?? .max
        return left == right ? lhs.entry.addedAt < rhs.entry.addedAt : left < right
    }

    /// La vidéo la plus récente d'abord : partager à nouveau un film déjà
    /// dans la liste le remonte en tête de la section.
    private func newestSocialFirst(_ lhs: WatchlistItem, _ rhs: WatchlistItem) -> Bool {
        let left = lhs.entry.socialSources.first?.at ?? lhs.entry.addedAt
        let right = rhs.entry.socialSources.first?.at ?? rhs.entry.addedAt
        return left > right
    }

    private func newestFirst(_ lhs: WatchlistItem, _ rhs: WatchlistItem) -> Bool {
        lhs.entry.addedAt > rhs.entry.addedAt
    }

    /// Dans le groupe des recommandations, c'est la date de l'envoi qui
    /// compte, pas celle de l'ajout : les deux diffèrent quand le film était
    /// déjà dans la liste avant d'être recommandé.
    private func newestRecommendationFirst(_ lhs: WatchlistItem, _ rhs: WatchlistItem) -> Bool {
        let left = lhs.entry.recommendedBy.first?.at ?? lhs.entry.addedAt
        let right = rhs.entry.recommendedBy.first?.at ?? rhs.entry.addedAt
        return left > right
    }

    // MARK: - Proposition du soir

    private func pickTonight(from pool: [WatchlistItem], rejected: Set<String>, into result: inout Arrangement) {
        // On ne propose pas ce soir un épisode qui sort vendredi.
        let launchable = pool.filter { !$0.isAwaitingEpisode }
        result.tonightHasAlternative = launchable.count > 1
        guard !launchable.isEmpty else { return }

        var candidates = launchable.filter { !rejected.contains($0.id) }
        if candidates.isEmpty {
            // Tout a été écarté : on repart d'un tour neuf plutôt que de ne
            // rien proposer.
            result.restartsRound = true
            candidates = launchable
        }

        // Un film qui part bientôt passe devant, s'il se regarde vraiment ce
        // soir. Le plus proche de la fin d'abord, la note tranche.
        let leaving = candidates.filter { isLeaving($0) && isWatchableTonight($0) }
        if let soonest = leaving.compactMap({ expiry(of: $0)?.daysLeft }).min(),
           let best = leaving.filter({ expiry(of: $0)?.daysLeft == soonest })
               .max(by: { score($0) < score($1) }) {
            result.tonight = pick(best, among: leaving)
            return
        }

        let onPreferred = candidates.filter { $0.isAvailable(on: preferredProviderIDs) }
        let shortlist = onPreferred.isEmpty ? candidates : onPreferred
        guard let best = shortlist.max(by: { score($0) < score($1) }) else { return }
        result.tonight = pick(best, among: shortlist)
    }

    /// La carte retire la ligne de son groupe : un film qui part bientôt doit
    /// donc y garder son échéance, quelle que soit la raison qui l'a choisi.
    private func pick(_ item: WatchlistItem, among pool: [WatchlistItem]) -> TonightPick {
        guard let deadline = expiry(of: item), deadline.isSoon else {
            return TonightPick(item: item, reason: reason(for: item, among: pool))
        }
        return TonightPick(item: item, deadline: deadline, reason: strongReason(for: item))
    }

    /// Presser quelqu'un pour un film qu'il ne peut pas lancer ne sert à rien :
    /// il faut une plateforme à lui (n'importe laquelle s'il n'en a déclaré
    /// aucune), et une durée connue quand il a choisi son temps. `pool` a déjà
    /// écarté les films trop longs et les épisodes pas sortis.
    private func isWatchableTonight(_ item: WatchlistItem) -> Bool {
        let hasPlatform = preferredProviderIDs.isEmpty
            ? !item.providerIDs.isEmpty
            : item.isAvailable(on: preferredProviderIDs)
        return hasPlatform && (budget.maxMinutes == nil || item.runtimeMinutes != nil)
    }

    /// L'ancienneté pèse plus que la note : la proposition du soir sert d'abord
    /// à ressortir ce qui dort, sinon la liste ne se vide jamais par le bas.
    private func score(_ item: WatchlistItem) -> Double {
        var value = min(1, monthsWaiting(item) / 6) * 40
        value += (item.entry.voteAverage ?? 6.5) * 4
        if item.isAvailable(on: preferredProviderIDs) { value += 15 }
        if item.runtimeMinutes != nil { value += 5 }
        // Une recommandation d'ami pèse davantage qu'une disponibilité : c'est
        // le seul signal de la liste qui vienne d'un humain.
        if item.entry.isRecommended { value += 25 }
        return value
    }

    /// Ce que rien d'autre ne remplace, pas même l'échéance : qui l'a
    /// conseillé, où on en est de la saison.
    private func strongReason(for item: WatchlistItem) -> String? {
        // La provenance passe avant tout le reste : « quelqu'un que vous
        // suivez vous l'a conseillé » est l'argument le plus fort dont
        // dispose cet écran, et celui qu'aucun calcul ne peut produire.
        if let recommender = item.entry.recommendedBy.first {
            let others = item.entry.recommendedBy.count - 1
            if others > 0 {
                return others == 1
                    ? String(localized: "Recommandé par \(recommender.displayName) et \(others) autre.", bundle: .app)
                    : String(localized: "Recommandé par \(recommender.displayName) et \(others) autres.", bundle: .app)
            }
            return String(localized: "Recommandé par \(recommender.displayName).", bundle: .app)
        }

        // Une saison qu'on a commencée se reprend là où on l'a laissée : c'est
        // la raison la plus simple qu'un écran puisse donner.
        if item.entry.isSeason, let next = item.entry.nextEpisode, next > 1 {
            return String(localized: "Tu en es à l'épisode \(next).", bundle: .app)
        }
        return nil
    }

    private func reason(for item: WatchlistItem, among pool: [WatchlistItem]) -> String {
        if let strong = strongReason(for: item) { return strong }

        // Une date d'ajout absente (`distantPast`) ne dit rien de l'attente :
        // elle donnait « Dans ta liste depuis 24 000 mois ».
        let isDated = item.entry.addedAt.timeIntervalSince1970 > 0
        let months = isDated ? Int(monthsWaiting(item)) : 0
        // Avec une échéance, c'est le temps qui reste qui compte, pas celui
        // qui a passé.
        let deadline = expiry(of: item)
        if deadline == nil, months >= 3 {
            return String(localized: "Dans ta liste depuis \(months) mois.", bundle: .app)
        }
        if let runtime = item.runtimeMinutes,
           let shortest = pool.compactMap(\.runtimeMinutes).min(),
           runtime == shortest, pool.count > 2 {
            return String(localized: "Le plus court de ta liste qui rentre dans ton temps.", bundle: .app)
        }
        if let platform = preferredPlatformName(for: item) {
            return String(localized: "Sur \(platform), tu peux le lancer tout de suite.", bundle: .app)
        }
        // La note elle-même, et non « le mieux noté de ta liste » : le seuil
        // de 8 ne garantit pas qu'aucun autre film ne fasse mieux.
        if let rating = item.entry.voteAverage, rating >= 8 {
            let ratingText = rating.formatted(
                .number.precision(.fractionLength(1)).locale(AppLanguage.current.locale)
            )
            return String(localized: "Note : \(ratingText) sur 10.", bundle: .app)
        }
        if let deadline { return deadline.sentence }
        // « Depuis un moment » n'est vrai que d'une entrée sans date, qui
        // date d'avant l'horodatage. Les autres attendent moins de trois mois.
        guard isDated else {
            return String(localized: "Il est dans ta liste depuis un moment.", bundle: .app)
        }
        if months >= 1 {
            return String(localized: "Dans ta liste depuis \(months) mois.", bundle: .app)
        }
        return String(localized: "Dans ta liste depuis moins d'un mois.", bundle: .app)
    }

    private func preferredPlatformName(for item: WatchlistItem) -> String? {
        item.providerIDs
            .first { preferredProviderIDs.contains($0) }
            .flatMap { platformNames[$0] }
    }

    private func monthsWaiting(_ item: WatchlistItem) -> Double {
        max(0, now.timeIntervalSince(item.entry.addedAt) / (30 * 86400))
    }
}
