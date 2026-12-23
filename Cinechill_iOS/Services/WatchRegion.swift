//
//  WatchRegion.swift
//  Cinechill_iOS
//

import Foundation
import StoreKit

/// Le pays dont on lit les catalogues de streaming.
///
/// Netflix n'a pas les mêmes films en France, en Belgique et au Canada.
/// L'app demandait la France pour tout le monde, en dur : hors de France, un
/// film annoncé « sur Netflix » pouvait ne pas y être.
///
/// Le pays vient du compte App Store, sans jamais lire la position. À défaut,
/// de la région réglée sur l'iPhone. Il se change à la main dans « Mes
/// plateformes », pour qui voyage ou garde un compte d'un autre pays.
///
/// Même montage que `AppLanguage` : la valeur se lit de partout, le store est
/// sa façade observable et le seul endroit d'où elle s'écrit.
nonisolated enum WatchRegion {
    /// Le code à deux lettres, joint à chaque requête (`X-Watch-Region`).
    nonisolated(unsafe) private(set) static var current: String = load()

    /// Le pays choisi à la main, s'il y en a un.
    static var manual: String? { stored(manualKey) }

    /// Le pays trouvé sans rien demander. Tant que l'App Store n'a pas
    /// répondu, la région de l'iPhone en tient lieu.
    static var automatic: String {
        stored(automaticKey) ?? valid(Locale.current.region?.identifier) ?? fallback
    }

    /// Vrai une fois que l'App Store a donné un pays.
    static var hasStoreAnswer: Bool { stored(automaticKey) != nil }

    static func setManual(_ code: String?) {
        UserDefaults.standard.set(valid(code), forKey: manualKey)
        current = load()
    }

    static func setAutomatic(_ code: String) {
        guard let code = valid(code) else { return }
        UserDefaults.standard.set(code, forKey: automaticKey)
        current = load()
    }

    /// Les pays dont TMDB connaît les plateformes (relevé du 23 décembre
    /// 2026). Ailleurs, on n'a rien à filtrer : la valeur de repli sert.
    static let supported: Set<String> = [
        "AD", "AE", "AG", "AL", "AO", "AR", "AT", "AU", "AZ", "BA", "BB", "BE", "BF", "BG", "BH", "BM",
        "BO", "BR", "BS", "BY", "BZ", "CA", "CD", "CH", "CI", "CL", "CM", "CO", "CR", "CU", "CV", "CY",
        "CZ", "DE", "DK", "DO", "DZ", "EC", "EE", "EG", "ES", "FI", "FJ", "FR", "GB", "GF", "GH", "GI",
        "GP", "GQ", "GR", "GT", "GY", "HK", "HN", "HR", "HU", "ID", "IE", "IL", "IN", "IQ", "IS", "IT",
        "JM", "JO", "JP", "KE", "KR", "KW", "LB", "LC", "LI", "LT", "LU", "LV", "LY", "MA", "MC", "MD",
        "ME", "MG", "MK", "ML", "MT", "MU", "MW", "MX", "MY", "MZ", "NE", "NG", "NI", "NL", "NO", "NZ",
        "OM", "PA", "PE", "PF", "PG", "PH", "PK", "PL", "PS", "PT", "PY", "QA", "RO", "RS", "RU", "SA",
        "SC", "SE", "SG", "SI", "SK", "SM", "SN", "SV", "TC", "TD", "TH", "TN", "TR", "TT", "TW", "TZ",
        "UA", "UG", "US", "UY", "VA", "VE", "XK", "YE", "ZA", "ZM", "ZW",
    ]

    private static let fallback = "FR"
    private static let manualKey = "watchRegion.manual"
    private static let automaticKey = "watchRegion.automatic"

    private static func load() -> String { manual ?? automatic }

    private static func stored(_ key: String) -> String? {
        valid(UserDefaults.standard.string(forKey: key))
    }

    /// L'App Store écrit « FRA », le reste du monde « FR » : la région
    /// système lit les deux.
    private static func valid(_ code: String?) -> String? {
        guard let code, !code.isEmpty,
              let region = Locale(identifier: "und_\(code)").region?.identifier,
              supported.contains(region) else { return nil }
        return region
    }
}

/// Le pays, observable par les vues.
@Observable
@MainActor
final class WatchRegionStore {
    static let shared = WatchRegionStore()

    private(set) var current: String = WatchRegion.current
    private(set) var isAutomatic: Bool = WatchRegion.manual == nil

    /// L'App Store a répondu, même sans pays (aucun compte sur l'iPhone).
    private var hasAsked = false

    private init() {}

    /// - Parameter code: `nil` pour revenir au pays de l'App Store.
    func select(_ code: String?) {
        WatchRegion.setManual(code)
        sync()
    }

    /// Relit le pays du compte App Store. Il change rarement : l'appel est
    /// local et ne coûte rien.
    func refresh() async {
        let storefront = await Storefront.current
        hasAsked = true
        guard let storefront else { return }
        WatchRegion.setAutomatic(storefront.countryCode)
        sync()
    }

    /// À la toute première ouverture, laisse à l'App Store le temps de
    /// répondre avant de charger quoi que ce soit : l'accueil partirait sinon
    /// sur la région de l'iPhone, puis se rechargerait. Jamais plus d'une
    /// seconde, et rien du tout aux ouvertures suivantes.
    func waitForFirstAnswer() async {
        guard !WatchRegion.hasStoreAnswer, !hasAsked else { return }
        Task { await self.refresh() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while !hasAsked, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    private func sync() {
        if current != WatchRegion.current { current = WatchRegion.current }
        let automatic = WatchRegion.manual == nil
        if isAutomatic != automatic { isAutomatic = automatic }
    }
}
