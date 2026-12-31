import DealRadarCore
import SwiftUI

struct WalletView: View {
    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore

    @State private var draftFeedURL = ""
    @State private var showFeedEditor = false
    @State private var showAddCardSheet = false
    @State private var isCardStackExpanded = false

    private var favoriteActiveDeals: [Deal] {
        catalogStore.allActiveDeals.filter { walletStore.isFavorite($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showAddCardSheet = true
                    } label: {
                        Label("添加具体银行卡（信用卡 / 借记卡）", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }

                    if walletStore.heldCards.isEmpty {
                        Text("尚未添加具体银行卡。例如输入「汇丰银联双币信用卡」或「中行借记卡」，即可一键过滤可用优惠。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        WalletCardStackView(
                            cards: walletStore.heldCards,
                            matchCountProvider: { card in
                                catalogStore.allActiveDeals.filter {
                                    CardDealMatcher.matches(
                                        deal: $0,
                                        card: card,
                                        presets: catalogStore.availableCardPresets
                                    )
                                }.count
                            },
                            isExpanded: $isCardStackExpanded,
                            onRemoveCard: { card in
                                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                                    walletStore.removeCard(id: card.id)
                                    if walletStore.heldCards.isEmpty {
                                        isCardStackExpanded = false
                                    }
                                }
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    HStack {
                        Text("我的银行卡（\(walletStore.heldCards.count)）")
                        Spacer()
                        if !walletStore.heldCards.isEmpty {
                            Button {
                                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                                    isCardStackExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(isCardStackExpanded ? "收起" : "展开")
                                    Image(systemName: isCardStackExpanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2.weight(.semibold))
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } footer: {
                    Text("卡片名称仅保存在本机 UserDefaults，不收集卡号，不上传至任何服务器。")
                }

                Section("关注卡组织与银行（推荐加权）") {
                    ForEach(Institution.cardNetworks + Institution.banks) { institution in
                        Button {
                            walletStore.toggleInstitution(institution)
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(institution.brandColor)
                                    .frame(width: 10, height: 10)
                                Text(institution.displayName)
                                    .foregroundStyle(.primary)
                                Text(institution.kind.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: walletStore.heldInstitutions.contains(institution) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(walletStore.heldInstitutions.contains(institution) ? Color.accentColor : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section("已收藏的未过期活动（\(favoriteActiveDeals.count)）") {
                    if favoriteActiveDeals.isEmpty {
                        Text("暂无收藏。在优惠详情页点击右上角书签即可收藏。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(favoriteActiveDeals) { deal in
                            NavigationLink {
                                DealDetailView(deal: deal)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(deal.title)
                                        .font(.subheadline.weight(.medium))
                                    Text("\(deal.institution.shortName) · \(deal.benefit.summary) · 截止 \(deal.validity.validUntil.isoString)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("每日自动更新") {
                    HStack {
                        Text("当前来源")
                        Spacer()
                        Text(catalogStore.currentOrigin?.displayName ?? "未加载")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("目录日期")
                        Spacer()
                        Text(catalogStore.currentCatalog?.validForDate.isoString ?? "-")
                            .foregroundStyle(.secondary)
                    }
                    if let lastSync = catalogStore.lastSyncDate {
                        HStack {
                            Text("最近同步")
                            Spacer()
                            Text(lastSync, style: .relative)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if catalogStore.droppedDealCount > 0 {
                        HStack {
                            Text("已拦截格式异常条目")
                            Spacer()
                            Text("\(catalogStore.droppedDealCount) 条")
                                .foregroundStyle(.orange)
                        }
                    }

                    Button {
                        Task { await catalogStore.refresh(force: true) }
                    } label: {
                        HStack {
                            Text("立即检查更新")
                            Spacer()
                            if catalogStore.isRefreshing {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                    }

                    Button("配置远程目录地址") {
                        draftFeedURL = catalogStore.feedURLString
                        showFeedEditor = true
                    }
                }

                if let sources = catalogStore.currentCatalog?.sources {
                    Section("合法渠道透明清单") {
                        ForEach(sources) { source in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(source.displayName)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(source.activeDealCount) 项")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(source.fetchStatus.displayName) · robots: \(source.robotsAllowed ? "允许" : "禁止")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("我的卡包")
            .sheet(isPresented: $showAddCardSheet) {
                AddCardSheet()
            }
            .alert("远程更新地址（HTTPS）", isPresented: $showFeedEditor) {
                TextField("https://...", text: $draftFeedURL)
                    .disableURLAutoCapitalization()
                    .autocorrectionDisabled()
                Button("保存") {
                    catalogStore.saveFeedURL(draftFeedURL)
                }
                Button("恢复默认") {
                    catalogStore.resetFeedURL()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("每日 06:00（北京时间）由仓库自动任务生成合法优惠 JSON，App 支持 ETag 增量更新。")
            }
        }
    }
}
