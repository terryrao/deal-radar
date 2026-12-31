import datetime as dt
import sys
import unittest
from pathlib import Path

PIPELINE_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PIPELINE_DIR))

import playwright_collector as pc  # noqa: E402


class PlaywrightCollectorTests(unittest.TestCase):
    def test_extract_benefit_from_text_variants(self) -> None:
        b1 = pc.extract_benefit_from_text("加油扫码支付满200元立减25元")
        self.assertEqual(b1["kind"], "instantDiscount")
        self.assertEqual(b1["summary"], "满200减25")

        b2 = pc.extract_benefit_from_text("境外线下消费返现8%，最高450元")
        self.assertEqual(b2["kind"], "cashback")
        self.assertEqual(b2["ratePercent"], 8.0)
        self.assertEqual(b2["maxCapCny"], 450.0)

        b3 = pc.extract_benefit_from_text("网上国网APP充电享8折、单笔立减最高优惠20元")
        self.assertEqual(b3["kind"], "cashback")
        self.assertEqual(b3["summary"], "8折")
        self.assertEqual(b3["maxCapCny"], 20.0)

        b4 = pc.extract_benefit_from_text("赏高达 $2,300 「奖赏钱」")
        self.assertEqual(b4["kind"], "perk")
        self.assertIn("奖赏钱", b4["summary"])

    def test_extract_validity_window_and_expired_filter(self) -> None:
        ref = dt.date(2026, 12, 31)
        s1, e1, exp1 = pc.extract_validity_window("活动时间：2026年12月1日至2027年3月31日", ref)
        self.assertEqual((s1, e1, exp1), ("2026-12-01", "2027-03-31", True))

        s2, e2, exp2 = pc.extract_validity_window("限时优惠无明确日期", ref)
        self.assertEqual((s2, e2, exp2), ("2026-12-31", "2027-01-30", False))

        source = {
            "institution": "cmb",
            "displayName": "招商银行",
            "allowedDomains": ["cmbchina.com"],
        }
        expired = pc.normalize_raw_item_to_deal(
            {
                "title": "招行年末餐饮立减优惠",
                "subtitle": "截止日期 2026-12-30",
                "url": "https://cc.cmbchina.com/promotion/old",
            },
            source,
            ref,
        )
        self.assertIsNone(expired)

    def test_junk_filtering_and_soft_404_waf_detection(self) -> None:
        self.assertFalse(pc.is_promotional_item("消费者权益保护", "官网底部链接", "https://www.boc.cn/aboutboc/"))
        self.assertFalse(pc.is_promotional_item("随借金", "分期服务", "https://creditcard.cmbc.com.cn/"))
        self.assertTrue(pc.is_promotional_item("民生山姆联名信用卡", "山姆卓越会员双倍返利", "https://creditcard.cmbc.com.cn/p"))

        self.assertTrue(pc.detect_soft_404("银联国际", "页面没有找到，5秒后将带您进入银联国际首页"))
        self.assertTrue(pc.detect_soft_404("中国银行网站_银行卡_优惠活动_[撤]地区优惠", ""))
        self.assertTrue(pc.detect_waf_or_login(403, "Access Denied", "AkamaiGHost"))
        self.assertFalse(pc.detect_waf_or_login(200, "最红优惠网", "探索最红优惠"))

    def test_normalize_rejects_disallowed_domain(self) -> None:
        source = {
            "institution": "visa",
            "displayName": "Visa",
            "allowedDomains": ["visa.cn"],
        }
        deal = pc.normalize_raw_item_to_deal(
            {
                "title": "Visa 酒店九折优惠",
                "subtitle": "尊享酒店九折优惠",
                "url": "https://evil.example.org/offer",
            },
            source,
            dt.date(2026, 12, 31),
        )
        self.assertIsNone(deal)

    def test_infer_geo_classifies_japanese_department_store_as_overseas(self) -> None:
        geo = pc.infer_geo("阪急百货店 Visa持卡人享购物95折优惠", "visa")
        self.assertEqual(geo["scope"], "onlineGlobal")
        geo_sq = pc.infer_geo("民生新加坡航空联名信用卡 新航会籍快升", "cmbc")
        self.assertEqual(geo_sq["scope"], "onlineGlobal")

    def test_detect_broken_spa(self) -> None:
        self.assertTrue(pc.detect_broken_spa(2, 60, 150))
        self.assertTrue(pc.detect_broken_spa(0, 0, 20))
        self.assertFalse(pc.detect_broken_spa(0, 0, 656))


if __name__ == "__main__":
    unittest.main()
