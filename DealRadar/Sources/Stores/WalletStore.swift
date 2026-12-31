import DealRadarCore
import Foundation
import Observation

@MainActor
@Observable
public final class WalletStore {
    public private(set) var heldInstitutions: Set<Institution>
    public private(set) var favoriteDealIDs: Set<DealID>

    private let defaults: UserDefaults
    private let heldKey = "dealradar.wallet.heldInstitutions"
    private let favoritesKey = "dealradar.wallet.favoriteDealIDs"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedHeld = defaults.stringArray(forKey: heldKey) ?? []
        self.heldInstitutions = Set(savedHeld.compactMap(Institution.init(rawValue:)))

        let savedFavorites = defaults.stringArray(forKey: favoritesKey) ?? []
        self.favoriteDealIDs = Set(savedFavorites.compactMap(DealID.init))
    }

    public func toggleInstitution(_ institution: Institution) {
        if heldInstitutions.contains(institution) {
            heldInstitutions.remove(institution)
        } else {
            heldInstitutions.insert(institution)
        }
        defaults.set(heldInstitutions.map(\.rawValue).sorted(), forKey: heldKey)
    }

    public func isHeld(_ institution: Institution) -> Bool {
        heldInstitutions.contains(institution)
    }

    public func toggleFavorite(_ id: DealID) {
        if favoriteDealIDs.contains(id) {
            favoriteDealIDs.remove(id)
        } else {
            favoriteDealIDs.insert(id)
        }
        defaults.set(favoriteDealIDs.map(\.rawValue).sorted(), forKey: favoritesKey)
    }

    public func isFavorite(_ id: DealID) -> Bool {
        favoriteDealIDs.contains(id)
    }
}
