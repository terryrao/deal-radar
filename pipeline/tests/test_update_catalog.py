import copy
import datetime as dt
import json
import sys
import tempfile
import unittest
from pathlib import Path

PIPELINE_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PIPELINE_DIR))

import update_catalog  # noqa: E402


def make_sources_config() -> dict:
    return {
        "userAgent": "DealRadarTestBot/1.0",
        "sources": [
            {
                "institution": "cmb",
                "displayName": "招商银行",
                "officialUrl": "https://cc.cmbchina.com/",
                "robotsUrl": "https://cc.cmbchina.com/robots.txt",
                "allowedDomains": ["cmbchina.com"],
                "channelType": "official_web_and_bulletin",
                "crawlDelaySeconds": 0,
            }
        ],
    }


def make_deal(
    deal_id: str = "cmb-test-1",
    institution: str = "cmb",
    valid_from: str = "2026-12-01",
    valid_until: str = "2027-01-31",
    source_url: str = "https://cc.cmbchina.com/",
) -> dict:
    return {
        "id": deal_id,
        "institution": institution,
        "title": "测试活动",
        "subtitle": "测试副标题",
        "benefit": {
            "kind": "instantDiscount",
            "thresholdCny": 100,
            "discountCny": 30,
            "maxCapCny": 30,
            "summary": "满100减30",
        },
        "scenarios": ["dining"],
        "geo": {
            "scope": "nationwideMainland",
            "cities": [],
            "regionLabel": "全国通用",
            "hotspots": [],
        },
        "validFrom": valid_from,
        "validUntil": valid_until,
        "applicableCards": ["招商银行信用卡"],
        "requiresEnrollment": False,
        "enrollmentHint": None,
        "termsSummary": "以官方说明为准。",
        "sourceName": "招商银行信用卡中心",
        "sourceUrl": source_url,
        "verifiedAt": "2026-12-31",
    }


class UpdateCatalogTests(unittest.TestCase):
    def test_expiration_boundary_keeps_today_and_purges_yesterday(self) -> None:
        deals = [
            make_deal("cmb-yesterday", valid_until="2026-12-30"),
            make_deal("cmb-today", valid_until="2026-12-31"),
            make_deal("cmb-tomorrow", valid_until="2027-01-01"),
        ]
        catalog, report = update_catalog.build_catalog(
            make_sources_config(),
            deals,
            dt.date(2026, 12, 31),
            offline=True,
            now_utc=dt.datetime(2026, 12, 31, 1, 0, tzinfo=dt.timezone.utc),
        )
        ids = [d["id"] for d in catalog["deals"]]
        self.assertEqual(ids, ["cmb-today", "cmb-tomorrow"])
        self.assertEqual(report["expiredPurgedCount"], 1)
        self.assertEqual(report["expiredPurgedIds"], ["cmb-yesterday"])

    def test_robots_disallow_skips_fetch_and_marks_status(self) -> None:
        fetcher_called = False

        def disallow_robots(_robots_url: str, _target: str, _ua: str) -> tuple[bool, float | None]:
            return False, None

        def fail_if_called(_url: str, _ua: str) -> str:
            nonlocal fetcher_called
            fetcher_called = True
            return ""

        catalog, _ = update_catalog.build_catalog(
            make_sources_config(),
            [make_deal()],
            dt.date(2026, 12, 31),
            offline=False,
            robots_checker=disallow_robots,
            html_fetcher=fail_if_called,
            sleeper=lambda _: None,
        )
        self.assertFalse(fetcher_called)
        self.assertEqual(catalog["sources"][0]["fetchStatus"], "skipped_robots")
        self.assertFalse(catalog["sources"][0]["robotsAllowed"])

    def test_live_jsonld_offer_is_extracted_when_robots_allowed(self) -> None:
        sample_html = """
        <html><head>
        <script type="application/ld+json">
        {"@context":"https://schema.org","@type":"Offer","name":"CMB Spring Cashback","url":"https://cc.cmbchina.com/spring","validFrom":"2026-12-01","validThrough":"2027-03-31"}
        </script>
        </head><body></body></html>
        """
        catalog, _ = update_catalog.build_catalog(
            make_sources_config(),
            [make_deal()],
            dt.date(2026, 12, 31),
            offline=False,
            robots_checker=lambda _r, _t, _u: (True, 0.0),
            html_fetcher=lambda _u, _ua: sample_html,
            sleeper=lambda _: None,
        )
        self.assertEqual(catalog["sources"][0]["fetchStatus"], "live_fetched")
        self.assertEqual(len(catalog["deals"]), 2)
        self.assertTrue(any("spring" in d["id"] for d in catalog["deals"]))

    def test_validation_rejects_malformed_deals(self) -> None:
        bad_threshold = copy.deepcopy(make_deal("bad-threshold"))
        bad_threshold["benefit"]["thresholdCny"] = -10

        bad_dates = make_deal("bad-dates", valid_from="2027-05-01", valid_until="2027-04-01")
        bad_url = make_deal("bad-url", source_url="http://cc.cmbchina.com/")
        bad_domain = make_deal("bad-domain", source_url="https://example.org/promo")
        bad_inst = make_deal("bad-inst", institution="unknown_bank")

        catalog, report = update_catalog.build_catalog(
            make_sources_config(),
            [bad_threshold, bad_dates, bad_url, bad_domain, bad_inst, make_deal("valid-one")],
            dt.date(2026, 12, 31),
            offline=True,
        )
        self.assertEqual([d["id"] for d in catalog["deals"]], ["valid-one"])
        self.assertEqual(report["invalidRejectedCount"], 5)

    def test_idempotent_output_and_atomic_write_parity(self) -> None:
        fixed_now = dt.datetime(2026, 12, 31, 2, 0, tzinfo=dt.timezone.utc)
        deals = [make_deal("cmb-b"), make_deal("cmb-a"), make_deal("cmb-a")]
        cat1, _ = update_catalog.build_catalog(
            make_sources_config(), deals, dt.date(2026, 12, 31), offline=True, now_utc=fixed_now
        )
        cat2, _ = update_catalog.build_catalog(
            make_sources_config(), list(reversed(deals)), dt.date(2026, 12, 31), offline=True, now_utc=fixed_now
        )
        self.assertEqual(cat1, cat2)
        self.assertEqual([d["id"] for d in cat1["deals"]], ["cmb-a", "cmb-b"])

        with tempfile.TemporaryDirectory() as tmp:
            p1 = Path(tmp) / "catalog.json"
            p2 = Path(tmp) / "BundledCatalog.json"
            update_catalog.atomic_write_json(p1, cat1)
            update_catalog.atomic_write_json(p2, cat1)
            self.assertEqual(p1.read_text(encoding="utf-8"), p2.read_text(encoding="utf-8"))
            parsed = json.loads(p1.read_text(encoding="utf-8"))
            self.assertEqual(parsed["schemaVersion"], 1)

    def test_card_presets_validation_and_order_preservation(self) -> None:
        presets = [
            {
                "id": "boc-second",
                "bank": "boc",
                "network": "unionpay",
                "name": "中行长城白金",
                "tier": "platinum",
                "aliases": ["长城白金"],
                "keywords": ["长城白金"],
            },
            {
                "id": "bad-bank",
                "bank": "unionpay",  # card network is not an issuing bank
                "network": "unionpay",
                "name": "错误银行卡",
                "tier": "platinum",
            },
            {
                "id": "bad-tier",
                "bank": "boc",
                "network": "visa",
                "name": "错误等级卡",
                "tier": "black_super",
            },
            {
                "id": "hsbc-first",
                "bank": "hsbc_hk",
                "network": "unionpay",
                "name": "汇丰 Pulse 银联双币钻石信用卡",
                "tier": "diamond",
            },
            {
                "id": "boc-second",  # duplicate id should be skipped
                "bank": "boc",
                "network": "unionpay",
                "name": "重复条目",
                "tier": "standard",
            },
            {
                "id": "boc-debit-ok",
                "bank": "boc",
                "network": "unionpay",
                "name": "中国银行长城银联借记卡",
                "tier": "standard",
                "cardType": "debit",
            },
            {
                "id": "boc-debit-bad-type",
                "bank": "boc",
                "network": "unionpay",
                "name": "非法卡类型",
                "tier": "standard",
                "cardType": "prepaid",
            },
        ]
        catalog, report = update_catalog.build_catalog(
            make_sources_config(),
            [make_deal()],
            dt.date(2026, 12, 31),
            card_presets=presets,
            offline=True,
        )
        self.assertEqual([p["id"] for p in catalog["cardPresets"]], ["boc-second", "hsbc-first", "boc-debit-ok"])
        self.assertEqual(catalog["cardPresets"][0]["cardType"], "credit")
        self.assertEqual(catalog["cardPresets"][2]["cardType"], "debit")
        self.assertEqual(report["cardPresetCount"], 3)
        self.assertEqual(report["invalidCardPresetCount"], 3)

    def test_octopus_institution_is_accepted(self) -> None:
        cfg = {
            "userAgent": "DealRadarTestBot/1.0",
            "sources": [
                {
                    "institution": "octopus",
                    "displayName": "香港八达通",
                    "officialUrl": "https://www.octopus.com.hk/sc/consumer/latest-promotions/index.html",
                    "robotsUrl": "https://www.octopus.com.hk/robots.txt",
                    "allowedDomains": ["octopus.com.hk"],
                    "channelType": "official_web_and_bulletin",
                    "crawlDelaySeconds": 0,
                }
            ],
        }
        deal = make_deal(
            "octopus-test-1",
            institution="octopus",
            source_url="https://www.octopus.com.hk/sc/consumer/latest-promotions/index.html",
        )
        catalog, report = update_catalog.build_catalog(cfg, [deal], dt.date(2026, 12, 31), offline=True)
        self.assertEqual([d["id"] for d in catalog["deals"]], ["octopus-test-1"])
        self.assertEqual(report["invalidRejectedCount"], 0)

    def test_playwright_snapshot_merges_deduplicates_and_tracks_broken_links(self) -> None:
        snapshot = {
            "sources": [
                {
                    "institution": "cmb",
                    "fetchStatus": "broken_link",
                    "robotsAllowed": True,
                    "checkedAt": "2026-12-31T04:00:00Z",
                }
            ],
            "deals": [
                make_deal("cmb-pw-dup-title"),  # same title "测试活动" as verified deal
                {
                    **make_deal("cmb-live-new"),
                    "title": "招行全新线上立减活动",
                },
            ],
        }
        catalog, report = update_catalog.build_catalog(
            make_sources_config(),
            [make_deal("cmb-verified")],
            dt.date(2026, 12, 31),
            playwright_snapshot=snapshot,
        )
        self.assertEqual([d["id"] for d in catalog["deals"]], ["cmb-live-new", "cmb-verified"])
        self.assertEqual(report["liveExtractedCount"], 2)
        self.assertEqual(len(report["brokenLinks"]), 1)
        self.assertEqual(catalog["sources"][0]["fetchStatus"], "broken_link")


if __name__ == "__main__":
    unittest.main()
