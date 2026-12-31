# 卡惠雷达 (Deal Radar)

面向中国境内信用卡用户的 iOS 优惠聚合应用。使用 Swift 6 和 SwiftUI 构建，支持按消费场景、地理位置和已持卡片智能推荐满减、返现与高端礼遇活动。

## 支持机构

- 卡组织（3）：中国银联、万事达卡、Visa
- 银行（4）：中国银行、招商银行、民生银行、香港汇丰银行

## 合法数据源与每日更新

应用不直接抓取银行网页。所有数据经由仓库内的合规管道统一汇总与核验。

1. `pipeline/sources.json` 登记 7 家机构的官方 HTTPS 活动页与 `robots.txt` 地址。
2. `pipeline/update_catalog.py` 先校验 `robots.txt` 并遵守请求间隔，仅解析官方公开页面中的标准 JSON-LD 结构数据，同时合并经人工核验的官方公告库 `pipeline/verified_official_deals.json`。
3. 管道按 `Asia/Shanghai` 时区自动剔除已过期活动，执行 schema 校验后以原子写入方式生成 `data/catalog.json`、`DealRadar/Resources/BundledCatalog.json` 和 `data/update-report.json`。
4. `.github/workflows/daily-update.yml` 每天北京时间 06:00（`22:00 UTC`）自动运行更新、校验并提交新目录。
5. iOS 端通过 `ETag` 增量拉取最新 `catalog.json`，支持 `BGAppRefreshTask` 后台刷新，同时在应用内和 `DealRadarCore` 读取路径再次按北京时间过滤过期活动，确保过期活动不会展示。

> 具体名额、适用商户和活动条款以各卡组织或银行官方页面为准。点击详情页底部按钮会在应用内通过 `SFSafariViewController` 直接打开官方 HTTPS 页面。

## 项目结构

```text
pipeline/                  Python 标准库合规采集管道与单元测试
data/                      每日生成的目录 JSON 与更新报告
Packages/DealRadarCore/    纯 Swift 6 领域包（数据模型、严格解析、过期过滤、推荐引擎）
DealRadar/                 SwiftUI iOS 17+ 客户端（定位、场景筛选、卡包、详情、更新页）
scripts/                   确定性图标生成与 Xcode 工程生成脚本
.github/workflows/         每日自动更新工作流
```

## 在 Mac 上直接运行验证

工程同时支持 iOS 17+ 与 macOS 14+。在本机 Mac 上未安装 iOS 模拟器运行时，可以直接编译并启动原生 macOS 窗口验证全部功能。

```bash
./scripts/run_mac.sh
```

也可以在 Xcode 中打开 `DealRadar.xcodeproj`，将顶部运行目标切换为 `My Mac` 后按 `⌘R` 运行。

## 安装到 iPhone

1. 在 macOS 上安装 Xcode，打开 `DealRadar.xcodeproj`。
2. 在左侧选中 `DealRadar` 工程和 Target，进入 `Signing & Capabilities`。
3. 勾选 `Automatically manage signing`，在 `Team` 中选择个人或开发者 Apple ID。
4. 使用免费个人 Apple ID 时，如 `com.terryrao.dealradar` 已被占用，修改 `Bundle Identifier` 为唯一值（例如 `com.yourname.dealradar`）。
5. 用数据线连接 iPhone 并信任此电脑，选择真机目标后点击 Run（⌘R）。
6. 首次安装后在 iPhone 打开「设置 > 通用 > VPN 与设备管理」信任开发者证书。

## 本地开发与验证命令

```bash
# 运行管道单元测试并离线更新目录
python3 -m unittest discover -s pipeline/tests -v
python3 pipeline/update_catalog.py --offline

# 使用 Playwright 实时采集官方公开活动并合并（遵守 robots.txt 与死链检查）
uv venv pipeline/.venv && uv pip install --python pipeline/.venv/bin/python -r pipeline/requirements.txt
pipeline/.venv/bin/python pipeline/playwright_collector.py
python3 pipeline/update_catalog.py --playwright-snapshot data/playwright-snapshot.json --fail-on-broken-links

# 运行 Swift 领域包单元测试（含真实 catalog.json 契约测试）
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Packages/DealRadarCore

# 重新生成应用图标与 Xcode 工程（幂等输出）
python3 scripts/generate_app_icon.py
python3 scripts/generate_xcodeproj.py

# 构建 iOS 模拟器版本
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project DealRadar.xcodeproj -scheme DealRadar \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/DealRadarDerivedData CODE_SIGNING_ALLOWED=NO build

# 构建 iOS 真机版本
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project DealRadar.xcodeproj -scheme DealRadar \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/DealRadarDerivedDataDevice CODE_SIGNING_ALLOWED=NO build
```

## 启用云端每日自动更新

将本仓库推送至 GitHub 后，GitHub Actions 会按日自动更新 `data/catalog.json`。如果使用自己的仓库地址，可在 App「我的卡包 > 配置远程目录地址」中填入对应的 `raw.githubusercontent.com` HTTPS 链接。
