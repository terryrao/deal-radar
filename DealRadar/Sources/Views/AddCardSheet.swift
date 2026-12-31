import DealRadarCore
import SwiftUI

struct AddCardSheet: View {
    @Environment(WalletStore.self) private var walletStore
    @Environment(CatalogStore.self) private var catalogStore
    @Environment(\.dismiss) private var dismiss

    var onCardAdded: ((UserCard) -> Void)?

    @State private var selectedBank: Institution = .hsbcHK
    @State private var selectedPresetID: String = "custom"
    @State private var cardNameInput: String = ""
    @State private var selectedNetwork: Institution = .unionpay
    @State private var selectedCardType: CardType = .credit
    @State private var selectedTier: CardTier = .platinum

    private var bankPresets: [CardPreset] {
        CardCatalog.presets(for: selectedBank, in: catalogStore.availableCardPresets)
    }

    private var quickSuggestions: [CardPreset] {
        let trimmed = cardNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return Array(CardCatalog.searchPresets(query: trimmed, in: catalogStore.availableCardPresets).prefix(5))
    }

    private var previewCard: UserCard {
        let presets = catalogStore.availableCardPresets
        let matchedPreset = CardCatalog.preset(withID: selectedPresetID == "custom" ? nil : selectedPresetID, in: presets)
        return CardCatalog.makeUserCard(
            name: cardNameInput,
            bank: selectedBank,
            network: selectedNetwork,
            tier: selectedCardType == .debit ? .standard : selectedTier,
            cardType: selectedCardType,
            preset: matchedPreset,
            in: presets
        )
    }

    private var matchingPreviewDeals: [Deal] {
        let card = previewCard
        let presets = catalogStore.availableCardPresets
        return catalogStore.allActiveDeals.filter {
            CardDealMatcher.matches(deal: $0, card: card, presets: presets)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("方式一：输入或搜索卡名") {
                    TextField("如：汇丰银联双币信用卡 或 中行借记卡", text: $cardNameInput)
                        .disableURLAutoCapitalization()
                        .onChange(of: cardNameInput) { _, newValue in
                            handleTextChange(newValue)
                        }

                    if !quickSuggestions.isEmpty {
                        ForEach(quickSuggestions) { preset in
                            Button {
                                applyPreset(preset)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(preset.bank.displayName) · \(preset.network.shortName) · \(preset.cardType == .debit ? preset.cardType.shortName : preset.tier.shortName)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: selectedPresetID == preset.id ? "checkmark.circle.fill" : "arrow.up.left.circle")
                                        .foregroundStyle(selectedPresetID == preset.id ? Color.accentColor : Color.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("方式二：按银行下拉选择") {
                    Picker("发卡银行", selection: $selectedBank) {
                        ForEach(Institution.banks) { bank in
                            Text(bank.displayName).tag(bank)
                        }
                    }
                    .onChange(of: selectedBank) { _, newBank in
                        let presets = CardCatalog.presets(for: newBank, in: catalogStore.availableCardPresets)
                        if let first = presets.first, selectedPresetID != "custom", !presets.contains(where: { $0.id == selectedPresetID }) {
                            applyPreset(first)
                        }
                    }

                    Picker("具体银行卡", selection: $selectedPresetID) {
                        Text("自定义卡名...").tag("custom")
                        ForEach(bankPresets) { preset in
                            Text(preset.name).tag(preset.id)
                        }
                    }
                    .onChange(of: selectedPresetID) { _, newID in
                        if let preset = CardCatalog.preset(withID: newID, in: catalogStore.availableCardPresets) {
                            cardNameInput = preset.name
                            selectedBank = preset.bank
                            selectedNetwork = preset.network
                            selectedCardType = preset.cardType
                            selectedTier = preset.cardType == .debit ? .standard : preset.tier
                        }
                    }

                    Picker("卡片类型", selection: $selectedCardType) {
                        ForEach(CardType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .onChange(of: selectedCardType) { _, newType in
                        if newType == .debit {
                            selectedTier = .standard
                        }
                    }

                    Picker("卡组织", selection: $selectedNetwork) {
                        ForEach(Institution.cardNetworks) { network in
                            Text(network.displayName).tag(network)
                        }
                    }

                    if selectedCardType == .credit {
                        Picker("卡等级", selection: $selectedTier) {
                            ForEach(CardTier.allCases) { tier in
                                Text(tier.displayName).tag(tier)
                            }
                        }
                    }
                }

                Section("当前可匹配优惠预览（\(matchingPreviewDeals.count) 项）") {
                    if matchingPreviewDeals.isEmpty {
                        Text("当前目录暂无匹配该卡的活动，可检查卡组织与卡等级。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(matchingPreviewDeals.prefix(5)) { deal in
                            HStack(spacing: 8) {
                                Text(deal.institution.shortName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(deal.institution.brandColor, in: Capsule())
                                Text(deal.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text(deal.benefit.summary)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.red)
                            }
                        }
                        if matchingPreviewDeals.count > 5 {
                            Text("另有 \(matchingPreviewDeals.count - 5) 项优惠，保存后可在推荐页查看。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Text("卡种预设随每日 catalog.json 自动更新（当前共 \(catalogStore.availableCardPresets.count) 张），仅保存在本机 UserDefaults，不上传卡号。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("添加我的银行卡")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let card = previewCard
                        walletStore.addCard(card)
                        onCardAdded?(card)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 580)
        #endif
    }

    private func applyPreset(_ preset: CardPreset) {
        selectedBank = preset.bank
        selectedNetwork = preset.network
        selectedCardType = preset.cardType
        selectedTier = preset.cardType == .debit ? .standard : preset.tier
        selectedPresetID = preset.id
        cardNameInput = preset.name
    }

    private func handleTextChange(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            selectedPresetID = "custom"
            return
        }
        let presets = catalogStore.availableCardPresets
        if let current = CardCatalog.preset(withID: selectedPresetID, in: presets), current.name == trimmed {
            return
        }
        let inferred = CardCatalog.inferAttributes(
            fromText: trimmed,
            fallbackBank: selectedBank,
            fallbackNetwork: selectedNetwork,
            in: presets
        )
        if let bank = inferred.bank {
            selectedBank = bank
        }
        if let network = inferred.network {
            selectedNetwork = network
        }
        selectedCardType = inferred.cardType
        selectedTier = inferred.cardType == .debit ? .standard : inferred.tier
        selectedPresetID = inferred.matchedPreset?.id ?? "custom"
    }
}
