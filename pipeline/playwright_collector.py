#!/usr/bin/env python3
"""Compliant Playwright collector for public credit card promotion pages.

Respects robots.txt, detects HTTP 404 / soft-404 broken links, stops cleanly on
WAF/CAPTCHA/login walls without bypassing them, and writes normalized schema v1
candidates atomically to data/playwright-snapshot.json.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import html as html_lib
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

PIPELINE_DIR = Path(__file__).resolve().parent
if str(PIPELINE_DIR) not in sys.path:
    sys.path.insert(0, str(PIPELINE_DIR))

from update_catalog import (  # noqa: E402
    DEFAULT_SOURCES_PATH,
    REPO_ROOT,
    SHANGHAI_TZ,
    atomic_write_json,
    host_matches_allowed_domains,
    is_valid_https_url,
    parse_iso_date,
)

DEFAULT_SNAPSHOT_OUTPUT = REPO_ROOT / "data" / "playwright-snapshot.json"
MAX_DEALS_PER_SOURCE = 6
MAX_DEALS_BY_SOURCE = {"unionpay": 10, "octopus": 8}

UNSUPPORTED_BANK_MARKERS = (
    "广发",
    "工行",
    "工商银行",
    "农行",
    "农业银行",
    "中信",
    "建行",
    "建设银行",
    "交行",
    "交通银行",
    "浦发",
    "兴业",
    "光大",
    "平安",
    "邮储",
    "citi",
    "大新",
    "dah-sing",
    "渣打",
    "东亚",
    "恒生",
    "星展",
    "安信",
)

SOFT_404_MARKERS = (
    "页面没有找到",
    "页面不存在",
    "您访问的页面不存在",
    "404 not found",
    "[撤]地区优惠",
)

WAF_OR_LOGIN_MARKERS = (
    "access denied",
    "akamai",
    "verify you are human",
    "cloudflare",
    "captcha",
    "请先登录",
    "请输入验证码",
)

JUNK_KEYWORDS = (
    "消费者权益保护",
    "版权声明",
    "网站地图",
    "隐私声明",
    "隐私政策",
    "使用条款",
    "联系我们",
    "咨询与投诉",
    "营销资质查询",
    "终止营业公告",
    "外呼外显号码",
    "随借金",
    "全民乐分期",
    "额度|账单",
    "招聘",
    "网点地图",
    "在线客服",
)

PROMO_SIGNAL_KEYWORDS = (
    "满",
    "减",
    "返现",
    "返利",
    "回赠",
    "立减",
    "折",
    "免单",
    "免费",
    "奖赏钱",
    "会籍",
    "贵宾",
    "优惠",
    "礼遇",
    "积分",
    "里程",
)

DATE_FULL_RE = re.compile(r"(\d{4})\s*[年\-/\.]\s*(\d{1,2})\s*[月\-/\.]\s*(\d{1,2})\s*日?")
MANJIAN_RE = re.compile(r"满\s*(?:人民币|RMB|￥|¥)?\s*(\d+(?:\.\d+)?)\s*(?:元)?\s*(?:立)?减\s*(?:最高)?\s*(?:人民币|RMB|￥|¥)?\s*(\d+(?:\.\d+)?)")
FOREIGN_MANJIAN_RE = re.compile(r"满\s*([A-Z\$¥￥]{1,3}\d+(?:\.\d+)?)\s*(?:即可)?(?:立)?减\s*([A-Z\$¥￥]{1,3}\d+(?:\.\d+)?)")
HK_DISCOUNT_RE = re.compile(r"(?:立减|即减|减)\s*(?:HK\$|MOP\$?/?|港元)?\s*(?:HK\$|MOP\$?|\$)?\s*(\d[\d,]*)(?:\s*港元)?")
HK_REBATE_RE = re.compile(r"(?:回赠|可享|享高达|可赚|赚高达|赏高达)\s*(?:高达)?\s*(?:HK\$|\$)\s*(\d[\d,]*)")
CASHBACK_PCT_RE = re.compile(r"(?:返现|回赠|返利|立减)[^\d]{0,4}(\d+(?:\.\d+)?)\s*%")
DISCOUNT_FOLD_RE = re.compile(r"(\d(?:\.\d)?|九|八|七|六|五|95|85|88)\s*折")
MAX_CAP_RE = re.compile(r"(?:最高|高达|至高)[^\d]{0,6}(?:人民币|RMB|￥|¥|\$)?\s*(\d[\d,]*(?:\.\d+)?)")

FOLD_MAP = {"九": "9", "八": "8", "七": "7", "六": "6", "五": "5"}


def detect_soft_404(title: str, body_text: str) -> bool:
    combined = f"{title} {body_text}".lower()
    return any(marker.lower() in combined for marker in SOFT_404_MARKERS)


def detect_waf_or_login(status: int | None, title: str, body_text: str) -> bool:
    if status in (401, 403, 429):
        return True
    combined = f"{title} {body_text[:1200]}".lower()
    return any(marker.lower() in combined for marker in WAF_OR_LOGIN_MARKERS)


def detect_broken_spa(api_5xx_count: int, skeleton_count: int, visible_text_len: int) -> bool:
    return (api_5xx_count > 0 and (skeleton_count >= 10 or visible_text_len < 300)) or visible_text_len < 40


def is_unsupported_bank_promo(title: str, subtitle: str = "") -> bool:
    combined = f"{title} {subtitle}".lower()
    return any(marker.lower() in combined for marker in UNSUPPORTED_BANK_MARKERS)


def is_promotional_item(title: str, subtitle: str, url: str) -> bool:
    clean_title = title.strip()
    if len(clean_title) < 4 or not is_valid_https_url(url):
        return False
    combined = f"{clean_title} {subtitle}"
    if any(bad in combined for bad in JUNK_KEYWORDS):
        return False
    return any(sig in combined for sig in PROMO_SIGNAL_KEYWORDS)


def extract_benefit_from_text(text: str) -> dict[str, Any]:
    """Parse structured benefit from Chinese promotional copy."""
    m = MANJIAN_RE.search(text)
    if m:
        threshold = float(m.group(1))
        discount = float(m.group(2))
        if threshold > 0 and discount > 0:
            t_str = f"{int(threshold)}" if threshold.is_integer() else f"{threshold}"
            d_str = f"{int(discount)}" if discount.is_integer() else f"{discount}"
            return {
                "kind": "instantDiscount",
                "thresholdCny": threshold,
                "discountCny": discount,
                "maxCapCny": discount,
                "summary": f"满{t_str}减{d_str}",
            }

    fm = FOREIGN_MANJIAN_RE.search(text)
    if fm:
        return {
            "kind": "perk",
            "summary": f"满{fm.group(1)}减{fm.group(2)}",
        }

    if any(token in text for token in ("HK$", "港元", "MOP")):
        hdm = HK_DISCOUNT_RE.search(text)
        if hdm:
            return {"kind": "perk", "summary": f"立减HK${hdm.group(1)}"}

    if "奖赏钱" not in text:
        hrm = HK_REBATE_RE.search(text)
        if hrm:
            return {"kind": "perk", "summary": f"回赠HK${hrm.group(1)}"}

    cm = CASHBACK_PCT_RE.search(text)
    if cm:
        rate = float(cm.group(1))
        if 0 < rate <= 100:
            r_str = f"{int(rate)}" if rate.is_integer() else f"{rate}"
            cap_m = MAX_CAP_RE.search(text)
            max_cap: float | None = None
            if cap_m:
                try:
                    val = float(cap_m.group(1).replace(",", ""))
                    if val > 0:
                        max_cap = val
                except ValueError:
                    pass
            label = f"返现{r_str}%" if ("返现" in text or "回赠" in text) else f"最高减{r_str}%"
            benefit: dict[str, Any] = {
                "kind": "cashback",
                "thresholdCny": 0,
                "ratePercent": rate,
                "summary": label,
            }
            if max_cap is not None:
                benefit["maxCapCny"] = max_cap
            return benefit

    dm = DISCOUNT_FOLD_RE.search(text)
    if dm:
        raw_fold = FOLD_MAP.get(dm.group(1), dm.group(1))
        try:
            fold_val = float(raw_fold)
            if raw_fold in ("95", "85", "88"):
                rate = round(100.0 - fold_val, 1)
                summary = f"{raw_fold}折"
            elif 1 <= fold_val < 10:
                rate = round((10.0 - fold_val) * 10.0, 1)
                summary = f"{raw_fold}折"
            else:
                return {"kind": "perk", "summary": "官方礼遇"}
            benefit = {
                "kind": "cashback",
                "thresholdCny": 0,
                "ratePercent": min(rate, 50.0),
                "summary": summary,
            }
            cap_m = MAX_CAP_RE.search(text)
            if cap_m:
                try:
                    val = float(cap_m.group(1).replace(",", ""))
                    if val > 0:
                        benefit["maxCapCny"] = val
                except ValueError:
                    pass
            return benefit
        except ValueError:
            pass

    if "奖赏钱" in text:
        cap_m = MAX_CAP_RE.search(text)
        if cap_m:
            return {"kind": "perk", "summary": f"奖赏钱${cap_m.group(1)}"}
        return {"kind": "perk", "summary": "奖赏钱回赠"}
    if "免费" in text or "免单" in text:
        return {"kind": "perk", "summary": "免费礼遇"}
    if "会籍" in text:
        return {"kind": "perk", "summary": "会籍礼遇"}
    if "双倍返利" in text or "返利" in text:
        return {"kind": "perk", "summary": "消费返利"}
    return {"kind": "perk", "summary": "官方优惠"}


def extract_validity_window(
    text: str,
    reference_date: dt.date,
) -> tuple[str, str, bool]:
    """Extract (validFrom, validUntil, isExplicit) from promotional text."""
    found: list[dt.date] = []
    for y, mo, da in DATE_FULL_RE.findall(text):
        try:
            d = dt.date(int(y), int(mo), int(da))
            if 2024 <= d.year <= 2032:
                found.append(d)
        except ValueError:
            continue

    if len(found) >= 2:
        start = min(found)
        end = max(found)
        return start.isoformat(), end.isoformat(), True
    if len(found) == 1:
        end = found[0]
        start = min(reference_date, end)
        return start.isoformat(), end.isoformat(), True

    # Rolling 30-day window for active listing cards without explicit end date.
    return reference_date.isoformat(), (reference_date + dt.timedelta(days=30)).isoformat(), False


def infer_scenarios(text: str, categories: list[str] | None = None) -> list[str]:
    blob = f"{text} {' '.join(categories or [])}".lower()
    scenarios: list[str] = []
    rules = [
        ("dining", ("餐饮", "美馔", "餐厅", "午餐", "晚餐", "自助", "美食", "dining", "food")),
        ("coffeeTea", ("咖啡", "茶饮", "下午茶", "星巴克", "瑞幸")),
        ("supermarket", ("超市", "商超", "山姆", "百货", "购物", "shopping", "零售", "百佳", "万宁")),
        ("commute", ("充电", "加油", "石油", "地铁", "公交", "打车", "出行", "车车", "停车", "八达通", "的士", "计程车", "巴士")),
        ("hotelTravel", ("酒店", "度假", "旅游", "机票", "航司", "贵宾室", "水疗", "gha", "trip", "travel", "乐游")),
        ("ecommerce", ("网上", "线上", "电商", "网购", "app", "海淘")),
        ("crossBorder", ("境外", "海外", "香港", "澳门", "日本", "大阪", "澳洲", "墨尔本", "免税", "外币", "跨境", "八达通")),
        ("entertainment", ("影票", "电影", "娱乐", "演出", "视频会员", "entertainment")),
    ]
    for scenario, keywords in rules:
        if any(k in blob for k in keywords):
            scenarios.append(scenario)
    return scenarios or ["ecommerce"]


def infer_geo(text: str, institution: str, locations: list[str] | None = None) -> dict[str, Any]:
    blob = f"{text} {' '.join(locations or [])}".lower()
    if institution == "octopus":
        return {
            "scope": "hongKongMacau",
            "cities": ["香港"],
            "regionLabel": "中国香港八达通适用渠道",
            "hotspots": [],
        }
    if institution == "hsbc_hk" or any(k in blob for k in ("香港", "澳门", "hong kong", "macau", "tsim sha tsui", "central")):
        return {
            "scope": "hongKongMacau",
            "cities": ["香港"],
            "regionLabel": "中国香港及指定商户",
            "hotspots": [],
        }
    if any(k in blob for k in ("日本", "大阪", "阪急", "澳洲", "墨尔本", "布里斯班", "新加坡", "新航", "外币", "免税", "海外", "境外", "全球", "lanserhof", "chiva-som", "gha")):
        return {
            "scope": "onlineGlobal",
            "cities": [],
            "regionLabel": "境外及全球合作商户",
            "hotspots": [],
        }
    return {
        "scope": "nationwideMainland",
        "cities": [],
        "regionLabel": "全国适用渠道（以官方为准）",
        "hotspots": [],
    }


def infer_applicable_cards(
    text: str,
    institution: str,
    display_name: str,
    card_types: list[str] | None = None,
) -> list[str]:
    if card_types:
        cleaned = [str(c).strip() for c in card_types if str(c).strip()]
        if cleaned:
            return cleaned[:4]
    low = text.lower()
    if institution == "visa":
        cards: list[str] = []
        if "infinite" in low or "无限" in low:
            cards.append("Visa无限卡")
        if "signature" in low or "御玺" in low:
            cards.append("Visa御玺卡")
        if cards:
            return cards
        return ["Visa信用卡（全等级）"]
    if institution == "cmbc":
        if "山姆" in text:
            return ["民生山姆联名信用卡"]
        if "车车" in text:
            return ["民生车车信用卡（白金）", "民生银联白金信用卡"]
        if "中国石油" in text:
            return ["民生银联标准信用卡", "民生银联白金信用卡"]
        if "新加坡航空" in text:
            return ["民生万事达世界信用卡"]
        return ["民生银联个人信用卡"]
    if institution == "hsbc_hk":
        return ["汇丰信用卡（香港发行）"]
    if institution == "cmb":
        return ["招商银行个人信用卡"]
    if institution == "boc":
        return ["中国银行境内发行信用卡"]
    if institution == "unionpay":
        return ["银联信用卡（62开头）"]
    if institution == "octopus":
        return ["香港八达通 / 手机八达通（不限发卡行）"]
    return [f"{display_name}合资格信用卡"]


def normalize_raw_item_to_deal(
    raw: dict[str, Any],
    source: dict[str, Any],
    reference_date: dt.date,
) -> dict[str, Any] | None:
    """Convert a scraped raw item into a schema v1 deal dict, or None if invalid/junk/expired."""
    title = re.sub(r"\s+", " ", str(raw.get("title") or "")).strip()
    subtitle = re.sub(r"\s+", " ", str(raw.get("subtitle") or "")).strip()
    url = str(raw.get("url") or "").strip()
    inst = source["institution"]

    if not is_promotional_item(title, subtitle, url):
        return None
    if not host_matches_allowed_domains(url, source["allowedDomains"]):
        return None

    combined = f"{title} {subtitle}"
    raw_from = parse_iso_date(raw.get("validFrom"))
    raw_until = parse_iso_date(raw.get("validUntil"))
    if raw_from and raw_until and raw_until >= raw_from:
        valid_from = raw_from.isoformat()
        valid_until = raw_until.isoformat()
        explicit_date = True
    else:
        valid_from, valid_until, explicit_date = extract_validity_window(combined, reference_date)
    if dt.date.fromisoformat(valid_until) < reference_date:
        return None

    benefit = extract_benefit_from_text(combined)
    scenarios = infer_scenarios(combined, raw.get("categories"))
    geo = infer_geo(combined, inst, raw.get("locations"))
    cards = infer_applicable_cards(combined, inst, source["displayName"], raw.get("cardTypes"))

    digest = hashlib.sha256(f"{inst}|{title}|{url}".encode("utf-8")).hexdigest()[:10]
    terms = (
        "活动由 Playwright 从官方公开页面自动提取；名额、适用商户与细则以官方活动页为准。"
        if explicit_date
        else "活动由 Playwright 从官方公开页面自动提取；具体截止日期、名额与细则以官方活动页为准。"
    )

    return {
        "id": f"{inst}-pw-{digest}",
        "institution": inst,
        "title": title[:80],
        "subtitle": (subtitle or f"{source['displayName']}官方公开活动")[:140],
        "benefit": benefit,
        "scenarios": scenarios,
        "geo": geo,
        "validFrom": valid_from,
        "validUntil": valid_until,
        "applicableCards": cards,
        "requiresEnrollment": "报名" in combined or "登记" in combined or "预约" in combined,
        "enrollmentHint": "请点击下方按钮前往官方活动页查看是否需提前登记。" if ("报名" in combined or "登记" in combined) else None,
        "termsSummary": terms,
        "sourceName": f"{source['displayName']}（自动抓取）",
        "sourceUrl": url,
        "verifiedAt": reference_date.isoformat(),
    }


def check_robots_allowed(robots_url: str, target_url: str, user_agent: str) -> bool:
    rp = urllib.robotparser.RobotFileParser()
    req = urllib.request.Request(robots_url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=10) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
    rp.parse(raw.splitlines())
    return rp.can_fetch(user_agent, target_url)


def _extract_hsbc_hk(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    api_url = "https://www.redhotoffers.hsbc.com.hk/api/offer-listing?offerCategory=latest-offers&page=1"
    raw_items: list[dict[str, Any]] = []
    captured: list[dict[str, Any]] = []

    def on_response(resp: Any) -> None:
        if "api/offer-listing" in resp.url and resp.status == 200:
            try:
                payload = resp.json()
                if isinstance(payload, dict) and isinstance(payload.get("offerItems"), list):
                    captured.extend(payload["offerItems"])
            except Exception:
                pass

    page.on("response", on_response)
    try:
        resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=22000)
        try:
            page.wait_for_load_state("networkidle", timeout=10000)
        except Exception:
            pass
        page.wait_for_timeout(1200)
        status = resp.status if resp else None
        title = page.title() or ""
        body = page.evaluate("() => document.body?.innerText || ''")
        if detect_soft_404(title, body):
            raise RuntimeError("BROKEN_LINK")
        if detect_waf_or_login(status, title, body):
            raise RuntimeError("BLOCKED_WAF")
    finally:
        try:
            page.remove_listener("response", on_response)
        except Exception:
            pass

    if not captured:
        try:
            req = urllib.request.Request(
                api_url,
                headers={"User-Agent": "Mozilla/5.0", "Accept": "application/json"},
            )
            with urllib.request.urlopen(req, timeout=10) as r:
                payload = json.loads(r.read().decode("utf-8", errors="replace"))
                captured = payload.get("offerItems", [])
        except Exception:
            pass

    for item in captured:
        rel_url = str(item.get("url") or "").strip()
        full_url = urllib.parse.urljoin("https://www.redhotoffers.hsbc.com.hk/", rel_url)
        raw_items.append(
            {
                "title": str(item.get("title") or "").strip(),
                "subtitle": str(item.get("description") or "").strip(),
                "url": full_url,
                "categories": item.get("offerCategory") or [],
                "locations": item.get("location") or [],
                "cardTypes": item.get("cardType") or [],
            }
        )
    return raw_items


def _extract_visa(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=25000)
    try:
        page.wait_for_load_state("networkidle", timeout=10000)
    except Exception:
        pass
    page.wait_for_timeout(1200)
    status = resp.status if resp else None
    title = page.title() or ""
    body = page.evaluate("() => document.body?.innerText || ''")
    if status in (404, 410) or detect_soft_404(title, body):
        raise RuntimeError("BROKEN_LINK")
    if detect_waf_or_login(status, title, body):
        raise RuntimeError("BLOCKED_WAF")

    cards = page.evaluate(
        """() => {
          const out = [];
          const seen = new Set();
          for (const a of document.querySelectorAll('a[href*="/visa-offers-and-perks/"]')) {
            const href = a.href || '';
            if (!href.startsWith('https://') || href.endsWith('/visa-offers-and-perks/') || seen.has(href)) continue;
            seen.add(href);
            const box = a.closest('li, article, div[class*="card"], div[class*="offer"]') || a;
            const raw = (box.innerText || a.innerText || '').replace(/\\s+/g, ' ').trim();
            const linkText = (a.innerText || '').replace(/\\s+/g, ' ').trim();
            if (linkText.length >= 6 || raw.length >= 10) {
              out.push({ title: linkText.slice(0, 72) || raw.slice(0, 72), subtitle: raw, url: href });
            }
          }
          return out;
        }"""
    )
    return cards


def _extract_cmbc(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=25000)
    try:
        page.wait_for_load_state("networkidle", timeout=10000)
    except Exception:
        pass
    page.wait_for_timeout(1200)
    status = resp.status if resp else None
    title = page.title() or ""
    body = page.evaluate("() => document.body?.innerText || ''")
    if status in (404, 410) or detect_soft_404(title, body):
        raise RuntimeError("BROKEN_LINK")
    if detect_waf_or_login(status, title, body):
        raise RuntimeError("BLOCKED_WAF")

    items = page.evaluate(
        """() => {
          const out = [];
          const seen = new Set();
          for (const a of document.querySelectorAll('a[href*="partNumber="], a[href*="active/web/wonderful"]')) {
            const href = a.href || '';
            if (!href.startsWith('https://') || seen.has(href)) continue;
            const text = (a.innerText || '').replace(/\\s+/g, ' ').trim();
            if (text.length < 12) continue;
            seen.add(href);
            const cleaned = text.replace(/立即申请\\s*>?/g, '').trim();
            const parts = cleaned.split(/(?=山姆|“网上国网”|可以插进|加油扫码|月消费达标|新户达标)/);
            const t = (parts[0] || cleaned).trim().slice(0, 38);
            out.push({ title: t, subtitle: cleaned.slice(0, 140), url: href });
          }
          return out;
        }"""
    )
    return items


def _extract_cmb(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=25000)
    try:
        page.wait_for_load_state("networkidle", timeout=8000)
    except Exception:
        pass
    page.wait_for_timeout(1000)
    status = resp.status if resp else None
    title = page.title() or ""
    body = page.evaluate("() => document.body?.innerText || ''")
    if status in (404, 410) or detect_soft_404(title, body):
        raise RuntimeError("BROKEN_LINK")
    if detect_waf_or_login(status, title, body):
        raise RuntimeError("BLOCKED_WAF")

    rows = page.evaluate(
        """() => {
          const out = [];
          for (const tr of document.querySelectorAll('table tr, li')) {
            const a = tr.querySelector('a[href]');
            const txt = (tr.innerText || '').replace(/\\s+/g, ' ').trim();
            if (!a || txt.length < 8 || txt.length > 140) continue;
            const href = a.href || '';
            if (!href.startsWith('https://')) continue;
            if (/\\d{4}-\\d{2}-\\d{2}/.test(txt)) {
              out.push({ title: (a.innerText || txt).trim().slice(0, 60), subtitle: txt, url: href });
            }
          }
          return out;
        }"""
    )
    return rows


def _extract_generic(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    api_5xx_count = 0

    def on_response(resp: Any) -> None:
        nonlocal api_5xx_count
        if resp.status >= 500:
            api_5xx_count += 1

    page.on("response", on_response)
    try:
        resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=25000)
        try:
            page.wait_for_load_state("networkidle", timeout=8000)
        except Exception:
            pass
        page.wait_for_timeout(1500)
        status = resp.status if resp else None
        title = page.title() or ""
        body = page.evaluate("() => document.body?.innerText || ''")
        skeleton_count = page.evaluate(
            "() => document.querySelectorAll('[class*=\"skeleton\"]').length"
        )
        visible_text_len = page.evaluate(
            "() => (document.body?.innerText || '').trim().length"
        )
    finally:
        try:
            page.remove_listener("response", on_response)
        except Exception:
            pass

    if status in (404, 410) or detect_soft_404(title, body):
        raise RuntimeError("BROKEN_LINK")
    if detect_waf_or_login(status, title, body):
        raise RuntimeError("BLOCKED_WAF")
    if detect_broken_spa(api_5xx_count, skeleton_count, visible_text_len):
        raise RuntimeError("BROKEN_LINK")

    return page.evaluate(
        """() => {
          const out = [];
          const seen = new Set();
          for (const a of document.querySelectorAll('a[href]')) {
            const href = a.href || '';
            const text = (a.innerText || '').replace(/\\s+/g, ' ').trim();
            if (!href.startsWith('https://') || text.length < 8 || text.length > 140 || seen.has(href)) continue;
            if (/优惠|返现|立减|满|折|奖赏|回赠|礼遇|活动/.test(text)) {
              seen.add(href);
              out.push({ title: text.slice(0, 65), subtitle: text, url: href });
            }
          }
          return out;
        }"""
    )


def _strip_html(value: str) -> str:
    text = re.sub(r"<[^>]+>", " ", value or "")
    text = html_lib.unescape(text)
    return re.sub(r"\s+", " ", text).strip()


def _ms_to_shanghai_date(ms_value: Any) -> str | None:
    if not isinstance(ms_value, (int, float)) or isinstance(ms_value, bool):
        return None
    try:
        return dt.datetime.fromtimestamp(ms_value / 1000.0, SHANGHAI_TZ).date().isoformat()
    except (ValueError, OSError, OverflowError):
        return None


def _fetch_unionpay_api_items(
    referer_url: str,
    params: dict[str, str],
) -> list[dict[str, Any]]:
    api_url = "https://www.unionpayintl.com/cardholderServ/serviceCenter/merchant/getNextPageMerchant"
    data = urllib.parse.urlencode(params).encode("utf-8")
    req = urllib.request.Request(
        api_url,
        data=data,
        headers={
            "User-Agent": "Mozilla/5.0",
            "Content-Type": "application/x-www-form-urlencoded",
            "Referer": referer_url,
        },
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        payload = json.loads(resp.read().decode("utf-8", errors="replace"))
    obj_list = payload.get("objList")
    return obj_list if isinstance(obj_list, list) else []


def _normalize_unionpay_api_record(it: dict[str, Any], force_hk: bool) -> dict[str, Any] | None:
    item_id = it.get("id")
    if not item_id:
        return None
    merchant = str(it.get("merchantName") or "").strip()
    title = str(it.get("offerTitle") or merchant).strip()
    intro = str(it.get("applicableCardsIntro") or "").strip()
    if not title or is_unsupported_bank_promo(title, intro):
        return None
    content = _strip_html(str(it.get("offerContent") or ""))
    subtitle = f"{merchant} {content}".strip() if merchant and merchant not in content else content
    subtitle = subtitle[:140]
    url = f"https://www.unionpayintl.com/cardholderServ/serviceCenter/merchant/{item_id}?type=1"

    card_types: list[str] | None = None
    if intro:
        if any(k in intro for k in ("中国大陆", "境内发行")) and "银联卡" in intro and "信用卡" not in intro:
            card_types = ["中国大陆发行的银联卡（含借记卡与信用卡）"]
        else:
            card_types = [intro[:48]]

    locations = ["香港"] if (force_hk or "香港" in title or "八达通" in title or "八达通" in merchant) else []
    record: dict[str, Any] = {
        "title": title,
        "subtitle": subtitle,
        "url": url,
        "locations": locations,
    }
    if card_types:
        record["cardTypes"] = card_types
    vf = _ms_to_shanghai_date(it.get("startTime"))
    vu = _ms_to_shanghai_date(it.get("endTime"))
    if vf and vu and vu >= vf:
        record["validFrom"] = vf
        record["validUntil"] = vu
    return record


def _extract_unionpay(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    homepage_items = _extract_generic(page, source)

    octopus_items: list[dict[str, Any]] = []
    hk_items: list[dict[str, Any]] = []
    queries = [
        ({"language": "cn", "offerFlag": "1", "status": "1", "page": "1", "pageSize": "10", "keyWord": "八达通"}, True, octopus_items),
        ({"language": "cn", "offerFlag": "1", "status": "1", "page": "1", "pageSize": "10", "countryId": "1006040"}, True, hk_items),
    ]
    for params, force_hk, bucket in queries:
        try:
            records = _fetch_unionpay_api_items(source["crawlUrl"], params)
        except Exception:
            continue
        for rec in records:
            norm = _normalize_unionpay_api_record(rec, force_hk=force_hk)
            if norm is not None:
                bucket.append(norm)

    # Order: Octopus offers first, then HK offers, then homepage fallback.
    octopus_priority: list[dict[str, Any]] = []
    octopus_other: list[dict[str, Any]] = []
    for item in octopus_items:
        blob = f"{item['title']} {item['subtitle']}"
        if "八达通" in blob:
            octopus_priority.append(item)
        else:
            octopus_other.append(item)

    merged: list[dict[str, Any]] = []
    seen_urls: set[str] = set()
    for item in (*octopus_priority, *hk_items, *octopus_other, *homepage_items):
        url = str(item.get("url") or "")
        if not url or url in seen_urls:
            continue
        seen_urls.add(url)
        merged.append(item)
    return merged


def _extract_octopus(page: Any, source: dict[str, Any]) -> list[dict[str, Any]]:
    api_5xx_count = 0

    def on_response(resp: Any) -> None:
        nonlocal api_5xx_count
        if resp.status >= 500:
            api_5xx_count += 1

    page.on("response", on_response)
    try:
        resp = page.goto(source["crawlUrl"], wait_until="domcontentloaded", timeout=25000)
        try:
            page.wait_for_load_state("networkidle", timeout=10000)
        except Exception:
            pass
        page.wait_for_timeout(1200)
        status = resp.status if resp else None
        title = page.title() or ""
        body = page.evaluate("() => document.body?.innerText || ''")
        skeleton_count = page.evaluate(
            "() => document.querySelectorAll('[class*=\"skeleton\"]').length"
        )
        visible_text_len = page.evaluate(
            "() => (document.body?.innerText || '').trim().length"
        )
    finally:
        try:
            page.remove_listener("response", on_response)
        except Exception:
            pass

    if status in (404, 410) or detect_soft_404(title, body):
        raise RuntimeError("BROKEN_LINK")
    if detect_waf_or_login(status, title, body):
        raise RuntimeError("BLOCKED_WAF")
    if detect_broken_spa(api_5xx_count, skeleton_count, visible_text_len):
        raise RuntimeError("BROKEN_LINK")

    raw_cards = page.evaluate(
        """() => {
          const out = [];
          const seen = new Set();
          const selector = 'a[href*="app.octopus.com.hk/reward/promotion"], a[href*="/latest-promotions/"], a[href*="promotionRegRefCode="]';
          for (const a of document.querySelectorAll(selector)) {
            const href = a.href || '';
            if (!href.startsWith('https://') || href.includes('/latest-promotions/index.html') || seen.has(href)) continue;
            const card = a.closest('div[class*="card"], div[class*="promo"], div[class*="item"], li, article') || a.parentElement || a;
            const rawText = (card.innerText || a.innerText || '').replace(/\\s+/g, ' ').trim();
            if (rawText.length < 6 || rawText.length > 260) continue;
            seen.add(href);
            out.push({ rawText, url: href });
          }
          return out;
        }"""
    )

    items: list[dict[str, Any]] = []
    for card in raw_cards:
        raw_text = re.sub(r"\s*详情\s*$", "", str(card.get("rawText") or "")).strip()
        url = str(card.get("url") or "").strip()
        if not raw_text or "已完结" in raw_text or "已结束" in raw_text:
            continue
        if is_unsupported_bank_promo(raw_text, url):
            continue
        if "汇丰" in raw_text:
            card_types = ["香港汇丰信用卡"]
        elif "中银" in raw_text:
            card_types = ["中银香港信用卡（BOCHK）"]
        elif "银联" in raw_text:
            card_types = ["八达通银联卡 / 银联卡（含借记卡）"]
        else:
            card_types = ["香港八达通 / 手机八达通（不限发卡行）"]

        items.append(
            {
                "title": raw_text[:72],
                "subtitle": raw_text[:140],
                "url": url,
                "locations": ["香港"],
                "categories": ["commute", "crossBorder"],
                "cardTypes": card_types,
            }
        )
    return items


EXTRACTORS = {
    "hsbc_hk": _extract_hsbc_hk,
    "visa": _extract_visa,
    "cmbc": _extract_cmbc,
    "cmb": _extract_cmb,
    "boc": _extract_generic,
    "unionpay": _extract_unionpay,
    "octopus": _extract_octopus,
}


def launch_browser(playwright: Any) -> Any:
    try:
        return playwright.chromium.launch(headless=True)
    except Exception:
        return playwright.chromium.launch(headless=True, channel="chrome")


def collect_snapshot(
    sources_config: dict[str, Any],
    reference_date: dt.date,
) -> dict[str, Any]:
    from playwright.sync_api import sync_playwright

    now_utc = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    user_agent = sources_config.get(
        "userAgent",
        "DealRadarBot/1.0 (+https://github.com/terryrao/deal-radar; public-promo-aggregator)",
    )
    source_statuses: list[dict[str, Any]] = []
    collected_deals: list[dict[str, Any]] = []

    with sync_playwright() as p:
        browser = launch_browser(p)
        context = browser.new_context(
            locale="zh-CN",
            viewport={"width": 1280, "height": 900},
        )
        page = context.new_page()

        for source in sources_config["sources"]:
            inst = source["institution"]
            official_url = source["officialUrl"]
            crawl_url = source.get("crawlUrl") or official_url
            robots_url = source["robotsUrl"]
            enabled = bool(source.get("playwrightEnabled", True))

            if not enabled:
                source_statuses.append(
                    {
                        "institution": inst,
                        "displayName": source["displayName"],
                        "officialUrl": official_url,
                        "channelType": source["channelType"],
                        "fetchStatus": "blocked_waf",
                        "robotsAllowed": True,
                        "checkedAt": now_utc,
                        "activeDealCount": 0,
                    }
                )
                continue

            robots_allowed = True
            try:
                robots_allowed = check_robots_allowed(robots_url, crawl_url, user_agent)
            except (urllib.error.URLError, TimeoutError, OSError):
                robots_allowed = True

            if not robots_allowed:
                source_statuses.append(
                    {
                        "institution": inst,
                        "displayName": source["displayName"],
                        "officialUrl": official_url,
                        "channelType": source["channelType"],
                        "fetchStatus": "skipped_robots",
                        "robotsAllowed": False,
                        "checkedAt": now_utc,
                        "activeDealCount": 0,
                    }
                )
                continue

            extractor = EXTRACTORS.get(inst, _extract_generic)
            fetch_status = "live_fetched"
            raw_items: list[dict[str, Any]] = []
            try:
                raw_items = extractor(page, source)
            except RuntimeError as exc:
                if str(exc) == "BROKEN_LINK":
                    fetch_status = "broken_link"
                elif str(exc) == "BLOCKED_WAF":
                    fetch_status = "blocked_waf"
                else:
                    fetch_status = "network_unavailable"
            except Exception:
                fetch_status = "network_unavailable"

            max_deals = MAX_DEALS_BY_SOURCE.get(inst, MAX_DEALS_PER_SOURCE)
            per_source_deals: list[dict[str, Any]] = []
            for raw_item in raw_items:
                deal = normalize_raw_item_to_deal(raw_item, source, reference_date)
                if deal is None:
                    continue
                per_source_deals.append(deal)
                if len(per_source_deals) >= max_deals:
                    break

            collected_deals.extend(per_source_deals)
            source_statuses.append(
                {
                    "institution": inst,
                    "displayName": source["displayName"],
                    "officialUrl": official_url,
                    "channelType": source["channelType"],
                    "fetchStatus": fetch_status,
                    "robotsAllowed": robots_allowed,
                    "checkedAt": now_utc,
                    "activeDealCount": len(per_source_deals),
                }
            )
            print(f"[{inst}] status={fetch_status} extracted={len(per_source_deals)}")

        browser.close()

    return {
        "schemaVersion": 1,
        "generatedAt": now_utc,
        "referenceDate": reference_date.isoformat(),
        "sources": source_statuses,
        "deals": collected_deals,
    }


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Collect live public credit card offers via Playwright.")
    parser.add_argument("--sources", type=Path, default=DEFAULT_SOURCES_PATH)
    parser.add_argument("--output", type=Path, default=DEFAULT_SNAPSHOT_OUTPUT)
    parser.add_argument("--reference-date", type=str, default=None)
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.reference_date:
        ref_date = parse_iso_date(args.reference_date)
        if ref_date is None:
            raise SystemExit(f"Invalid --reference-date: {args.reference_date}")
    else:
        ref_date = dt.datetime.now(SHANGHAI_TZ).date()

    sources_config = json.loads(args.sources.read_text(encoding="utf-8"))
    snapshot = collect_snapshot(sources_config, ref_date)
    atomic_write_json(args.output, snapshot)
    print(f"Wrote {args.output} with {len(snapshot['deals'])} live candidate deals.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
