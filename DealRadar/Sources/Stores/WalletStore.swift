import DealRadarCore
import Foundation
import Observation

@MainActor
@Observable
public final class WalletStore {
    public private(set) var heldCards: [UserCard]
    public private(set) var heldInstitutions: Set<Institution>
    public private(set) var favoriteDealIDs: Set<DealID>

    private let defaults: UserDefaults
    private let heldCardsKey = "dealradar.wallet.heldCards"
    private let heldKey = "dealradar.wallet.heldInstitutions"
    private let favoritesKey = "dealradar.wallet.favoriteDealIDs"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: heldCardsKey),
           let decoded = try? JSONDecoder().decode([UserCard].self, from: data)
        {
            self.heldCards = decoded
        } else {
            self.heldCards = []
        }

        let savedHeld = defaults.stringArray(forKey: heldKey) ?? []
        self.heldInstitutions = Set(savedHeld.compactMap(Institution.init(rawValue:)))

        let savedFavorites = defaults.stringArray(forKey: favoritesKey) ?? []
        self.favoriteDealIDs = Set(savedFavorites.compactMap(DealID.init))
    }

    public var effectiveHeldInstitutions: Set<Institution> {
        var result = heldInstitutions
        for card in heldCards {
            result.insert(card.bank)
            result.insert(card.network)
        }
        return result
    }

    public var hasAnyHeldSelection: Bool {
        !heldCards.isEmpty || !heldInstitutions.isEmpty
    }

    public func addCard(_ card: UserCard) {
        if let index = heldCards.firstIndex(where: { $0.id == card.id }) {
            heldCards[index] = card
        } else {
            heldCards.append(card)
        }
        persistHeldCards()
    }

    public func removeCard(id: String) {
        heldCards.removeAll { $0.id == id }
        persistHeldCards()
    }

    public func removeCards(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) {
            heldCards.remove(at: index)
        }
        persistHeldCards()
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
        effectiveHeldInstitutions.contains(institution)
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

    private func persistHeldCards() {
        if let data = try? JSONEncoder().encode(heldCards) {
            defaults.set(data, forKey: heldCardsKey)
        }
    }
}
