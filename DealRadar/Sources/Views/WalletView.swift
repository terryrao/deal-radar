import DealRadarCore
import SwiftUI

struct WalletView: View {
    @Environment(CatalogStore.self) private var catalogStore
    @Environment(WalletStore.self) private var walletStore

    @State private var draftFeedURL = ""
    @State private var showFeedEditor = false

    private var favoriteActiveDeals: [Deal] {
        catalogStore.allActiveDeals.filter { walletStore.isFavorite($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("我持有的卡组织与银行（推荐将优先加权）") {
                    ForEach(Institution.allCases) { institution in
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
                                Image(systemName: walletStore.isHeld(institution) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(walletStore.isHeld(institution) ? Color.accentColor : Color.secondary)
                            }
                        }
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
            .alert("远程更新地址（HTTPS）", isPresented: $showFeedEditor) {
                TextField("https://...", text: $draftFeedURL)
                    .textInputAutocapitalization(.never)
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
