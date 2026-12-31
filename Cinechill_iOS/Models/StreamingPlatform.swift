import Foundation

nonisolated struct StreamingPlatform: Identifiable, Hashable, Codable {
    let id: String
    let providerID: Int
    let name: String
    let logoPath: String?

    var shortLabel: String {
        String(name.prefix(2)).uppercased()
    }

    var logoURL: URL? {
        guard let logoPath, !logoPath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w92\(logoPath)")
    }
}

nonisolated extension StreamingPlatform {
    private struct CurationRule {
        let displayName: String
        let aliases: [String]
    }

    private static let curationRules: [CurationRule] = [
        CurationRule(displayName: "Netflix", aliases: ["netflix"]),
        CurationRule(displayName: "Prime Video", aliases: ["primevideo", "amazonprimevideo"]),
        CurationRule(displayName: "Disney +", aliases: ["disneyplus", "disney+"]),
        CurationRule(displayName: "Canal +", aliases: ["canal+", "canalplus"]),
        CurationRule(displayName: "Apple TV", aliases: ["appletv", "appletvplus"]),
        CurationRule(displayName: "HBO Max", aliases: ["hbomax", "max"]),
        CurationRule(displayName: "Paramount +", aliases: ["paramount+", "paramountplus"]),
        CurationRule(displayName: "Arte", aliases: ["arte"]),
        // TMDB l'écrit « TF1+ » : sans « tf1+ », la plateforme n'apparaissait jamais.
        CurationRule(displayName: "TF1", aliases: ["tf1plus", "tf1+"]),
        CurationRule(displayName: "Molotov TV", aliases: ["molotovtv", "molotov"])
    ]

    /// Les plateformes retirées de l'app, par identifiant TMDB. Pathé Home
    /// (2601) ne fait que louer et vendre : TMDB ne lui connaît aucun film
    /// inclus dans une offre (relu film par film le 15 novembre 2026). Une
    /// sélection enregistrée avant son retrait la perd à la lecture.
    static let retiredProviderIDs: Set<String> = ["2601"]

    /// Hors de France : les grandes plateformes de chaque pays, sous le nom
    /// que TMDB leur donne. Celles qui n'existent pas dans le pays demandé ne
    /// sont pas trouvées, et ne s'affichent donc pas. Quand une plateforme a
    /// plusieurs noms, le premier trouvé l'emporte.
    private static let worldwideAliases: [[String]] = [
        ["netflix"], ["amazonprimevideo"], ["disneyplus"], ["appletv"], ["hbomax", "max"],
        ["paramountplus", "paramountpluspremium"], ["hulu"], ["peacockpremium"], ["canal+"],
        ["crave"], ["icitoutv"], ["clubillico"], ["cbcgem"],
        ["rtbfauvio"], ["rtlplay"], ["vrtmax"], ["betvgo"], ["streamz"],
        ["playsuisse"], ["bluetv"], ["skyshowtime"], ["skygo", "sky"], ["nowtv"],
        ["bbciplayer"], ["itvx"], ["channel4"], ["5", "my5"],
        ["rtl+"], ["joyn"], ["wow"], ["magentatv"], ["ardmediathek"], ["zdf"],
        ["movistarplus+"], ["filmin"], ["atresplayer"], ["rtve"], ["rtpplay"],
        ["timvision"], ["infinity+"], ["mediasetinfinity"], ["raiplay"],
        ["viaplay"], ["videoland"], ["npostart"], ["player"], ["globoplay"],
        ["stan"], ["binge"], ["foxtelnow"], ["abciview"], ["sbsondemand"],
        ["jiohotstar"], ["zee5"], ["sonyliv"], ["unext"], ["shahidvip"],
        ["arte"], ["crunchyroll"], ["mubi"], ["tubitv"], ["plutotv"],
    ]

    /// En dessous, le pays n'a presque aucune plateforme connue de la liste :
    /// on complète avec les premières que TMDB y classe.
    private static let worldwideMinimum = 6

    /// Boutiques, agrégateurs et chaînes revendues dans une autre plateforme :
    /// rien à cocher là pour qui cherche où il est abonné.
    private static let resold =
        "justwatch|store|youtube|googleplay|amazonvideo|rakutentv|withads|netflixkids|(amazon|appletv|roku|premium)channel"

    /// Les identifiants d'une même plateforme selon les pays : Prime Video est
    /// 119 en France et en Belgique, 9 aux États-Unis et en Allemagne. Sans
    /// cette table, changer de pays décochait Prime Video.
    private static let sameService: [Set<String>] = [["9", "119"], ["531", "2303"], ["1899", "384"]]

    /// Réduit la liste brute des providers TMDB à la sélection de plateformes
    /// affichée dans l'app, pour le pays demandé.
    static func curated(from providers: [TMDBWatchProvider], region: String = WatchRegion.current) -> [StreamingPlatform] {
        region == "FR" ? curatedInFrance(from: providers) : curatedAbroad(from: providers, region: region)
    }

    private static func curatedInFrance(from providers: [TMDBWatchProvider]) -> [StreamingPlatform] {
        let normalizedProviders = providers.map { ($0, normalize($0.providerName)) }

        return curationRules.compactMap { rule in
            let aliases = Set(rule.aliases.map(normalize))
            return normalizedProviders.first { aliases.contains($0.1) }
                .map { StreamingPlatform(provider: $0.0, name: rule.displayName) }
        }
    }

    private static func curatedAbroad(from providers: [TMDBWatchProvider], region: String) -> [StreamingPlatform] {
        func rank(_ provider: TMDBWatchProvider) -> Int { provider.displayPriorities?[region] ?? .max }

        let ranked = providers.sorted { rank($0) < rank($1) }
        let byName = Dictionary(ranked.map { (normalize($0.providerName), $0) }, uniquingKeysWith: { first, _ in first })

        var kept = worldwideAliases.compactMap { aliases in
            aliases.lazy.compactMap { byName[$0] }.first
        }
        for provider in ranked where kept.count < worldwideMinimum {
            guard !kept.contains(where: { $0.providerID == provider.providerID }),
                  normalize(provider.providerName).range(of: resold, options: .regularExpression) == nil
            else { continue }
            kept.append(provider)
        }
        // Les noms français de l'app quand elle en a un : « Disney + ».
        return kept.map { provider in
            let name = normalize(provider.providerName)
            let known = curationRules.first { $0.aliases.map(normalize).contains(name) }
            return StreamingPlatform(provider: provider, name: known?.displayName ?? provider.providerName)
        }
    }

    /// Une sélection enregistrée, lue avec les plateformes du pays courant :
    /// chaque service sous l'identifiant qu'il porte ici, sans ceux qui n'y
    /// existent pas. Un répertoire vide n'a rien à dire : la sélection passe
    /// telle quelle.
    static func resolve(_ stored: Set<String>, in platforms: [StreamingPlatform]) -> Set<String> {
        guard !platforms.isEmpty else { return stored }
        let available = Set(platforms.map(\.id))
        return Set(stored.compactMap { localID($0, in: available) })
    }

    /// Ce que `resolve` écarte : gardé dans le compte pour le retour au pays.
    static func unavailable(_ stored: Set<String>, in platforms: [StreamingPlatform]) -> Set<String> {
        guard !platforms.isEmpty else { return [] }
        let available = Set(platforms.map(\.id))
        return stored.filter { localID($0, in: available) == nil }
    }

    private static func localID(_ id: String, in available: Set<String>) -> String? {
        if available.contains(id) { return id }
        return sameService.first { $0.contains(id) }?.first { available.contains($0) }
    }

    private init(provider: TMDBWatchProvider, name: String) {
        self.init(id: String(provider.providerID), providerID: provider.providerID, name: name, logoPath: provider.logoPath)
    }

    private static func normalize(_ raw: String) -> String {
        raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "[^a-z0-9+]", with: "", options: .regularExpression)
    }
}

