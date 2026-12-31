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

    def test_hk_octopus_benefit_and_filters(self) -> None:
        b1 = pc.extract_benefit_from_text("【香港地区】充值八达通卡立减HK$25")
        self.assertEqual(b1["kind"], "perk")
        self.assertEqual(b1["summary"], "立减HK$25")

        b2 = pc.extract_benefit_from_text("以汇丰信用卡申请自动增值服务可享高达$200签账回赠！")
        self.assertEqual(b2["kind"], "perk")
        self.assertEqual(b2["summary"], "回赠HK$200")

        self.assertTrue(pc.is_unsupported_bank_promo("广发信用卡银联手机Pay境外支付笔笔1%返现"))
        self.assertTrue(pc.is_unsupported_bank_promo("全新Citi八达通信用卡客户专享"))
        self.assertFalse(pc.is_unsupported_bank_promo("【香港地区】充值八达通卡立减HK$25", "中国大陆发行的银联卡"))

        geo = pc.infer_geo("用八达通卡申请自动增值服务可享$100", "octopus")
        self.assertEqual(geo["scope"], "hongKongMacau")
        self.assertEqual(geo["cities"], ["香港"])

        source = {
            "institution": "unionpay",
            "displayName": "中国银联",
            "allowedDomains": ["unionpayintl.com"],
        }
        deal = pc.normalize_raw_item_to_deal(
            {
                "title": "【香港地区】充值八达通卡立减HK$25",
                "subtitle": "以中国境内发行的银联卡在Apple钱包充值八达通",
                "url": "https://www.unionpayintl.com/cardholderServ/serviceCenter/merchant/1262320294218?type=1",
                "validFrom": "2026-12-24",
                "validUntil": "2027-02-14",
                "cardTypes": ["中国大陆发行的银联卡（含借记卡与信用卡）"],
                "locations": ["香港"],
            },
            source,
            dt.date(2026, 12, 31),
        )
        self.assertIsNotNone(deal)
        assert deal is not None
        self.assertEqual(deal["validFrom"], "2026-12-24")
        self.assertEqual(deal["validUntil"], "2027-02-14")
        self.assertEqual(deal["benefit"]["summary"], "立减HK$25")


if __name__ == "__main__":
    unittest.main()
