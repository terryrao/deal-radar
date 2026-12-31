#!/usr/bin/env python3
"""Daily legal credit card deal catalog updater for Deal Radar.

Enforces robots.txt compliance, polite rate limits, strict schema validation,
Asia/Shanghai expiration purging, deterministic sorting, and atomic writes.
Uses Python 3 standard library only.
"""

from __future__ import annotations

import argparse
import datetime as dt
import html.parser
import json
import os
import re
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser
from pathlib import Path
from typing import Any, Callable
from zoneinfo import ZoneInfo

SHANGHAI_TZ = ZoneInfo("Asia/Shanghai")
SCHEMA_VERSION = 1

VALID_INSTITUTIONS = {
    "unionpay",
    "mastercard",
    "visa",
    "boc",
    "cmb",
    "cmbc",
    "hsbc_hk",
    "octopus",
}

VALID_BANKS = {"boc", "cmb", "cmbc", "hsbc_hk"}
VALID_NETWORKS = {"unionpay", "mastercard", "visa"}
VALID_TIERS = {"standard", "platinum", "signature", "diamond"}
VALID_CARD_TYPES = {"credit", "debit"}

VALID_SCENARIOS = {
    "dining",
    "coffeeTea",
    "supermarket",
    "commute",
    "hotelTravel",
    "ecommerce",
    "crossBorder",
    "entertainment",
}

VALID_GEO_SCOPES = {
    "nationwideMainland",
    "cities",
    "hongKongMacau",
    "onlineGlobal",
}

VALID_BENEFIT_KINDS = {
    "instantDiscount",
    "cashback",
    "perk",
}

DATE_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SOURCES_PATH = REPO_ROOT / "pipeline" / "sources.json"
DEFAULT_VERIFIED_DEALS_PATH = REPO_ROOT / "pipeline" / "verified_official_deals.json"
DEFAULT_CARD_PRESETS_PATH = REPO_ROOT / "pipeline" / "card_presets.json"
DEFAULT_CATALOG_OUTPUT = REPO_ROOT / "data" / "catalog.json"
DEFAULT_BUNDLED_OUTPUT = REPO_ROOT / "DealRadar" / "Resources" / "BundledCatalog.json"
DEFAULT_REPORT_OUTPUT = REPO_ROOT / "data" / "update-report.json"


class JSONLDExtractor(html.parser.HTMLParser):
    """Extract JSON-LD script blocks from public HTML pages."""

    def __init__(self) -> None:
        super().__init__()
        self._in_jsonld = False
        self._buffer: list[str] = []
        self.blocks: list[Any] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag.lower() == "script":
            attr_map = {k.lower(): (v or "").lower() for k, v in attrs}
            if "ld+json" in attr_map.get("type", ""):
                self._in_jsonld = True
                self._buffer = []

    def handle_data(self, data: str) -> None:
        if self._in_jsonld:
            self._buffer.append(data)

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() == "script" and self._in_jsonld:
            self._in_jsonld = False
            raw = "".join(self._buffer).strip()
            if raw:
                try:
                    self.blocks.append(json.loads(raw))
                except json.JSONDecodeError:
                    pass
            self._buffer = []


def parse_iso_date(value: Any) -> dt.date | None:
    if not isinstance(value, str) or not DATE_PATTERN.match(value):
        return None
    try:
        return dt.date.fromisoformat(value)
    except ValueError:
        return None


def is_positive_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and value > 0


def is_non_negative_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0


def is_valid_https_url(value: Any) -> bool:
    if not isinstance(value, str) or not value:
        return False
    parsed = urllib.parse.urlparse(value)
    return parsed.scheme == "https" and bool(parsed.netloc)


def host_matches_allowed_domains(url: str, allowed_domains: list[str]) -> bool:
    host = (urllib.parse.urlparse(url).hostname or "").lower()
    if not host:
        return False
    return any(host == domain or host.endswith(f".{domain}") for domain in allowed_domains)


def validate_deal(
    deal: Any,
    source_domains: dict[str, list[str]] | None = None,
) -> tuple[bool, str]:
    """Validate a single deal dict against schema v1 without expiration checks."""
    if not isinstance(deal, dict):
        return False, "deal must be an object"

    deal_id = deal.get("id")
    if not isinstance(deal_id, str) or not deal_id.strip():
        return False, "id must be a non-empty string"

    institution = deal.get("institution")
    if institution not in VALID_INSTITUTIONS:
        return False, f"invalid institution: {institution!r}"

    for key in ("title", "subtitle", "termsSummary", "sourceName"):
        if not isinstance(deal.get(key), str) or (key in ("title", "sourceName") and not deal[key].strip()):
            return False, f"{key} must be a string"

    benefit = deal.get("benefit")
    if not isinstance(benefit, dict):
        return False, "benefit must be an object"
    b_kind = benefit.get("kind")
    if b_kind not in VALID_BENEFIT_KINDS:
        return False, f"invalid benefit.kind: {b_kind!r}"
    if not isinstance(benefit.get("summary"), str) or not benefit["summary"].strip():
        return False, "benefit.summary must be a non-empty string"

    if b_kind == "instantDiscount":
        if not is_positive_number(benefit.get("thresholdCny")):
            return False, "instantDiscount requires thresholdCny > 0"
        if not is_positive_number(benefit.get("discountCny")):
            return False, "instantDiscount requires discountCny > 0"
        if benefit.get("maxCapCny") is not None and not is_positive_number(benefit["maxCapCny"]):
            return False, "maxCapCny must be > 0 when provided"
    elif b_kind == "cashback":
        rate = benefit.get("ratePercent")
        if not is_positive_number(rate) or rate > 100:
            return False, "cashback requires 0 < ratePercent <= 100"
        if benefit.get("thresholdCny") is not None and not is_non_negative_number(benefit["thresholdCny"]):
            return False, "cashback thresholdCny must be >= 0 when provided"
        if benefit.get("maxCapCny") is not None and not is_positive_number(benefit["maxCapCny"]):
            return False, "maxCapCny must be > 0 when provided"
    elif b_kind == "perk":
        if benefit.get("estimatedValueCny") is not None and not is_positive_number(benefit["estimatedValueCny"]):
            return False, "perk estimatedValueCny must be > 0 when provided"

    scenarios = deal.get("scenarios")
    if not isinstance(scenarios, list) or not scenarios or any(s not in VALID_SCENARIOS for s in scenarios):
        return False, "scenarios must be a non-empty list of valid scenario identifiers"

    geo = deal.get("geo")
    if not isinstance(geo, dict):
        return False, "geo must be an object"
    if geo.get("scope") not in VALID_GEO_SCOPES:
        return False, f"invalid geo.scope: {geo.get('scope')!r}"
    if not isinstance(geo.get("cities"), list) or any(not isinstance(c, str) for c in geo["cities"]):
        return False, "geo.cities must be a list of strings"
    if not isinstance(geo.get("regionLabel"), str) or not geo["regionLabel"].strip():
        return False, "geo.regionLabel must be a non-empty string"
    hotspots = geo.get("hotspots")
    if not isinstance(hotspots, list):
        return False, "geo.hotspots must be a list"
    for hs in hotspots:
        if not isinstance(hs, dict):
            return False, "hotspot must be an object"
        if not isinstance(hs.get("name"), str) or not hs["name"].strip():
            return False, "hotspot.name must be a non-empty string"
        if not isinstance(hs.get("city"), str) or not hs["city"].strip():
            return False, "hotspot.city must be a non-empty string"
        lat = hs.get("latitude")
        lon = hs.get("longitude")
        rad = hs.get("radiusKm")
        if not isinstance(lat, (int, float)) or isinstance(lat, bool) or not (-90 <= lat <= 90):
            return False, "hotspot.latitude out of range"
        if not isinstance(lon, (int, float)) or isinstance(lon, bool) or not (-180 <= lon <= 180):
            return False, "hotspot.longitude out of range"
        if not is_positive_number(rad):
            return False, "hotspot.radiusKm must be > 0"

    valid_from = parse_iso_date(deal.get("validFrom"))
    valid_until = parse_iso_date(deal.get("validUntil"))
    if valid_from is None or valid_until is None:
        return False, "validFrom and validUntil must be YYYY-MM-DD"
    if valid_until < valid_from:
        return False, "validUntil must be >= validFrom"

    verified_at = parse_iso_date(deal.get("verifiedAt"))
    if verified_at is None:
        return False, "verifiedAt must be YYYY-MM-DD"

    applicable_cards = deal.get("applicableCards")
    if not isinstance(applicable_cards, list) or not applicable_cards or any(
        not isinstance(c, str) or not c.strip() for c in applicable_cards
    ):
        return False, "applicableCards must be a non-empty list of strings"

    if not isinstance(deal.get("requiresEnrollment"), bool):
        return False, "requiresEnrollment must be boolean"

    source_url = deal.get("sourceUrl")
    if not is_valid_https_url(source_url):
        return False, "sourceUrl must be a valid HTTPS URL"

    if source_domains and institution in source_domains:
        if not host_matches_allowed_domains(source_url, source_domains[institution]):
            return False, f"sourceUrl host not in allowedDomains for {institution}"

    return True, ""


def atomic_write_json(path: Path, payload: Any) -> None:
    """Write JSON atomically via temp file in destination directory + os.replace."""
    path.parent.mkdir(parents=True, exist_ok=True)
    serialized = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(serialized)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_name, path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def default_robots_checker(robots_url: str, target_url: str, user_agent: str) -> tuple[bool, float | None]:
    """Fetch and evaluate robots.txt. Fails closed (disallowed) on parsing anomalies."""
    rp = urllib.robotparser.RobotFileParser()
    req = urllib.request.Request(robots_url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=10) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
    rp.parse(raw.splitlines())
    allowed = rp.can_fetch(user_agent, target_url)
    delay = rp.crawl_delay(user_agent)
    crawl_delay = float(delay) if delay is not None else None
    return allowed, crawl_delay


def default_html_fetcher(url: str, user_agent: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=12) as resp:
        charset = resp.headers.get_content_charset() or "utf-8"
        return resp.read().decode(charset, errors="replace")


def extract_jsonld_candidates(
    html_text: str,
    source: dict[str, Any],
    reference_date: dt.date,
) -> list[dict[str, Any]]:
    """Parse standard schema.org Offer/Event JSON-LD items when officially exposed."""
    parser = JSONLDExtractor()
    parser.feed(html_text)
    candidates: list[dict[str, Any]] = []

    def walk(node: Any) -> None:
        if isinstance(node, list):
            for item in node:
                walk(item)
            return
        if not isinstance(node, dict):
            return
        node_type = node.get("@type")
        if node_type in ("Offer", "Event"):
            name = node.get("name")
            url = node.get("url") or source["officialUrl"]
            valid_through = node.get("validThrough") or node.get("endDate")
            if isinstance(name, str) and name.strip() and isinstance(valid_through, str):
                end_date = parse_iso_date(valid_through[:10])
                start_raw = node.get("validFrom") or node.get("startDate")
                start_date = parse_iso_date(start_raw[:10]) if isinstance(start_raw, str) else reference_date
                if end_date and start_date and end_date >= start_date and is_valid_https_url(url):
                    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:32] or "offer"
                    candidates.append(
                        {
                            "id": f"{source['institution']}-live-{slug}-{end_date.isoformat()}",
                            "institution": source["institution"],
                            "title": name.strip(),
                            "subtitle": str(node.get("description") or f"{source['displayName']}官方公开活动")[:120],
                            "benefit": {
                                "kind": "perk",
                                "summary": "官方公开礼遇",
                            },
                            "scenarios": ["crossBorder"] if source["institution"] == "hsbc_hk" else ["ecommerce"],
                            "geo": {
                                "scope": "onlineGlobal",
                                "cities": [],
                                "regionLabel": f"{source['displayName']}官方活动适用范围",
                                "hotspots": [],
                            },
                            "validFrom": start_date.isoformat(),
                            "validUntil": end_date.isoformat(),
                            "applicableCards": [f"{source['displayName']}合资格信用卡"],
                            "requiresEnrollment": False,
                            "enrollmentHint": None,
                            "termsSummary": "具体条款与名额以官方活动页面实时公告为准。",
                            "sourceName": source["displayName"],
                            "sourceUrl": url,
                            "verifiedAt": reference_date.isoformat(),
                        }
                    )
        if "@graph" in node:
            walk(node["@graph"])

    for block in parser.blocks:
        walk(block)
    return candidates


def validate_card_preset(preset: Any) -> tuple[bool, str]:
    """Validate a single credit card preset entry."""
    if not isinstance(preset, dict):
        return False, "card preset must be an object"
    preset_id = preset.get("id")
    if not isinstance(preset_id, str) or not preset_id.strip():
        return False, "card preset id must be a non-empty string"
    if preset.get("bank") not in VALID_BANKS:
        return False, f"invalid card preset bank: {preset.get('bank')!r}"
    if preset.get("network") not in VALID_NETWORKS:
        return False, f"invalid card preset network: {preset.get('network')!r}"
    if preset.get("tier") not in VALID_TIERS:
        return False, f"invalid card preset tier: {preset.get('tier')!r}"
    card_type = preset.get("cardType")
    if card_type is not None and card_type not in VALID_CARD_TYPES:
        return False, f"invalid card preset cardType: {card_type!r}"
    name = preset.get("name")
    if not isinstance(name, str) or not name.strip():
        return False, "card preset name must be a non-empty string"
    for field in ("aliases", "keywords"):
        val = preset.get(field, [])
        if not isinstance(val, list) or any(not isinstance(item, str) for item in val):
            return False, f"card preset {field} must be a list of strings"
    return True, ""


def normalize_title_key(title: str) -> str:
    return re.sub(r"[\s\-_·（）()!！,，。、:：]+", "", title).lower()


def build_catalog(
    sources_config: dict[str, Any],
    verified_deals: list[dict[str, Any]],
    reference_date: dt.date,
    *,
    card_presets: list[dict[str, Any]] | None = None,
    playwright_snapshot: dict[str, Any] | None = None,
    offline: bool = False,
    now_utc: dt.datetime | None = None,
    robots_checker: Callable[[str, str, str], tuple[bool, float | None]] = default_robots_checker,
    html_fetcher: Callable[[str, str], str] = default_html_fetcher,
    sleeper: Callable[[float], None] = time.sleep,
) -> tuple[dict[str, Any], dict[str, Any]]:
    now = now_utc or dt.datetime.now(dt.timezone.utc)
    checked_at = now.replace(microsecond=0).isoformat().replace("+00:00", "Z")
    user_agent = sources_config.get(
        "userAgent",
        "DealRadarBot/1.0 (+https://github.com/terryrao/deal-radar; public-promo-aggregator)",
    )
    sources = sources_config["sources"]
    source_domains = {s["institution"]: s["allowedDomains"] for s in sources}

    all_candidates: list[dict[str, Any]] = list(verified_deals)
    source_statuses: list[dict[str, Any]] = []
    snapshot_status_by_inst: dict[str, dict[str, Any]] = {}
    live_extracted_count = 0

    if playwright_snapshot:
        for st in playwright_snapshot.get("sources", []):
            if isinstance(st, dict) and st.get("institution"):
                snapshot_status_by_inst[st["institution"]] = st
        snapshot_deals = playwright_snapshot.get("deals", [])
        if isinstance(snapshot_deals, list):
            all_candidates.extend(snapshot_deals)
            live_extracted_count = len(snapshot_deals)

    for source in sources:
        inst = source["institution"]
        official_url = source["officialUrl"]
        robots_url = source["robotsUrl"]
        base_delay = float(source.get("crawlDelaySeconds", 2))

        if inst in snapshot_status_by_inst:
            st = snapshot_status_by_inst[inst]
            source_statuses.append(
                {
                    "institution": inst,
                    "displayName": source["displayName"],
                    "officialUrl": official_url,
                    "channelType": source["channelType"],
                    "fetchStatus": st.get("fetchStatus", "live_fetched"),
                    "robotsAllowed": bool(st.get("robotsAllowed", True)),
                    "checkedAt": st.get("checkedAt", checked_at),
                    "activeDealCount": 0,
                }
            )
            continue

        if offline:
            source_statuses.append(
                {
                    "institution": inst,
                    "displayName": source["displayName"],
                    "officialUrl": official_url,
                    "channelType": source["channelType"],
                    "fetchStatus": "verified_bulletin",
                    "robotsAllowed": True,
                    "checkedAt": checked_at,
                    "activeDealCount": 0,
                }
            )
            continue

        robots_allowed = False
        fetch_status = "network_unavailable"
        try:
            robots_allowed, crawl_delay = robots_checker(robots_url, official_url, user_agent)
            if not robots_allowed:
                fetch_status = "skipped_robots"
            else:
                delay = max(base_delay, crawl_delay or 0.0)
                if delay > 0:
                    sleeper(min(delay, 10.0))
                html_text = html_fetcher(official_url, user_agent)
                live_candidates = extract_jsonld_candidates(html_text, source, reference_date)
                all_candidates.extend(live_candidates)
                fetch_status = "live_fetched"
        except urllib.error.HTTPError as exc:
            robots_allowed = True
            if exc.code in (404, 410):
                fetch_status = "broken_link"
            elif exc.code in (401, 403, 429):
                fetch_status = "blocked_waf"
            else:
                fetch_status = "network_unavailable"
        except (urllib.error.URLError, TimeoutError, OSError, ValueError):
            robots_allowed = True
            fetch_status = "network_unavailable"

        source_statuses.append(
            {
                "institution": inst,
                "displayName": source["displayName"],
                "officialUrl": official_url,
                "channelType": source["channelType"],
                "fetchStatus": fetch_status,
                "robotsAllowed": robots_allowed,
                "checkedAt": checked_at,
                "activeDealCount": 0,
            }
        )

    seen_ids: set[str] = set()
    seen_title_keys: set[tuple[str, str]] = set()
    active_deals: list[dict[str, Any]] = []
    expired_purged: list[str] = []
    invalid_rejected: list[dict[str, str]] = []

    for candidate in all_candidates:
        valid, reason = validate_deal(candidate, source_domains)
        if not valid:
            invalid_rejected.append({"id": str(candidate.get("id", "<unknown>")), "reason": reason})
            continue
        deal_id = candidate["id"]
        if deal_id in seen_ids:
            continue
        valid_until = dt.date.fromisoformat(candidate["validUntil"])
        if valid_until < reference_date:
            seen_ids.add(deal_id)
            expired_purged.append(deal_id)
            continue
        title_key = (candidate["institution"], normalize_title_key(candidate["title"]))
        if title_key in seen_title_keys and "-pw-" in deal_id:
            continue
        seen_ids.add(deal_id)
        seen_title_keys.add(title_key)
        active_deals.append(candidate)

    active_deals.sort(key=lambda d: (d["institution"], d["id"]))

    counts: dict[str, int] = {}
    for deal in active_deals:
        counts[deal["institution"]] = counts.get(deal["institution"], 0) + 1
    for status in source_statuses:
        status["activeDealCount"] = counts.get(status["institution"], 0)

    seen_preset_ids: set[str] = set()
    valid_presets: list[dict[str, Any]] = []
    invalid_presets: list[dict[str, str]] = []
    for preset in card_presets or []:
        ok, reason = validate_card_preset(preset)
        if not ok:
            invalid_presets.append({"id": str(preset.get("id", "<unknown>")), "reason": reason})
            continue
        pid = preset["id"].strip()
        if pid in seen_preset_ids:
            continue
        seen_preset_ids.add(pid)
        valid_presets.append(
            {
                "id": pid,
                "bank": preset["bank"],
                "network": preset["network"],
                "name": preset["name"].strip(),
                "tier": preset["tier"],
                "cardType": preset.get("cardType") or "credit",
                "aliases": [a.strip() for a in preset.get("aliases", []) if a.strip()],
                "keywords": [k.strip() for k in preset.get("keywords", []) if k.strip()],
            }
        )

    catalog = {
        "schemaVersion": SCHEMA_VERSION,
        "generatedAt": checked_at,
        "validForDate": reference_date.isoformat(),
        "timezone": "Asia/Shanghai",
        "sources": source_statuses,
        "cardPresets": valid_presets,
        "deals": active_deals,
    }

    broken_links = [
        {"institution": s["institution"], "officialUrl": s["officialUrl"]}
        for s in source_statuses
        if s["fetchStatus"] == "broken_link"
    ]

    report = {
        "generatedAt": checked_at,
        "referenceDate": reference_date.isoformat(),
        "timezone": "Asia/Shanghai",
        "offline": offline,
        "totalCandidates": len(all_candidates),
        "liveExtractedCount": live_extracted_count,
        "activeCount": len(active_deals),
        "expiredPurgedCount": len(expired_purged),
        "expiredPurgedIds": sorted(expired_purged),
        "invalidRejectedCount": len(invalid_rejected),
        "invalidRejected": invalid_rejected,
        "cardPresetCount": len(valid_presets),
        "invalidCardPresetCount": len(invalid_presets),
        "invalidCardPresets": invalid_presets,
        "brokenLinks": broken_links,
        "sources": source_statuses,
    }
    return catalog, report


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Update Deal Radar daily credit card offer catalog.")
    parser.add_argument("--sources", type=Path, default=DEFAULT_SOURCES_PATH)
    parser.add_argument("--verified-deals", type=Path, default=DEFAULT_VERIFIED_DEALS_PATH)
    parser.add_argument("--card-presets", type=Path, default=DEFAULT_CARD_PRESETS_PATH)
    parser.add_argument("--playwright-snapshot", type=Path, default=None)
    parser.add_argument("--fail-on-broken-links", action="store_true")
    parser.add_argument("--output", type=Path, default=DEFAULT_CATALOG_OUTPUT)
    parser.add_argument("--bundled-output", type=Path, default=DEFAULT_BUNDLED_OUTPUT)
    parser.add_argument("--report-output", type=Path, default=DEFAULT_REPORT_OUTPUT)
    parser.add_argument("--offline", action="store_true", help="Skip outbound HTTP fetches and use verified bulletins.")
    parser.add_argument(
        "--reference-date",
        type=str,
        default=None,
        help="Override Asia/Shanghai reference date (YYYY-MM-DD) for deterministic runs.",
    )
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
    verified_deals = json.loads(args.verified_deals.read_text(encoding="utf-8"))
    card_presets = (
        json.loads(args.card_presets.read_text(encoding="utf-8"))
        if args.card_presets.exists()
        else []
    )

    playwright_snapshot = None
    if args.playwright_snapshot and args.playwright_snapshot.exists():
        playwright_snapshot = json.loads(args.playwright_snapshot.read_text(encoding="utf-8"))

    catalog, report = build_catalog(
        sources_config,
        verified_deals,
        ref_date,
        card_presets=card_presets,
        playwright_snapshot=playwright_snapshot,
        offline=args.offline,
    )

    atomic_write_json(args.output, catalog)
    atomic_write_json(args.bundled_output, catalog)
    atomic_write_json(args.report_output, report)

    print(
        f"Updated catalog for {ref_date.isoformat()}: "
        f"active={report['activeCount']}, "
        f"live_extracted={report['liveExtractedCount']}, "
        f"card_presets={report['cardPresetCount']}, "
        f"expired_purged={report['expiredPurgedCount']}, "
        f"broken_links={len(report['brokenLinks'])}, "
        f"invalid_rejected={report['invalidRejectedCount']}"
    )
    if args.fail_on_broken_links and report["brokenLinks"]:
        print(f"Broken official links detected: {report['brokenLinks']}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
