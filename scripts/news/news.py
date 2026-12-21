#!/usr/bin/env python3
"""
News & stock-ticker headline fetcher for Quickshell (end4-pC).

Supports:
- Distinct category feeds: business, markets, tech (alias: technology), health,
  stocks (selected stocks), all, world, science, sports, entertainment
- Multi-ticker selected stocks support (--tickers NVDA,AAPL,TSLA or --ticker NVDA)
- Optional API keys via environment variables (FINNHUB_API_KEY, NEWSAPI_KEY, NEWS_API_KEY, GNEWS_API_KEY)
  — never hardcoded, never accepted via CLI flags.
- Automatic zero-key fallback across multiple public RSS / Yahoo Finance / Hacker News endpoints.
- Disk caching, per-provider rate-limit backoff (HTTP 429 / Retry-After), and graceful offline fallback.
"""

import argparse
import datetime as dt
import email.utils
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

UA = os.environ.get(
    "QUICKSHELL_USER_AGENT",
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36",
)
CACHE_DIR = os.path.expanduser("~/.cache/quickshell/news")
RATE_LIMIT_FILE = os.path.join(CACHE_DIR, "rate_limits.json")

CATEGORY_TTL_SEC = 180
TICKER_TTL_SEC = 90
MIN_FORCE_INTERVAL_SEC = 15
DEFAULT_TIMEOUT_SEC = 10

CATEGORY_ALIASES = {
    "technology": "tech",
    "stock": "stocks",
    "ticker": "stocks",
    "tickers": "stocks",
    "top": "all",
}

VALID_CATEGORIES = {
    "business",
    "markets",
    "tech",
    "health",
    "stocks",
    "all",
    "world",
    "science",
    "sports",
    "entertainment",
}

# Ordered zero-key public RSS feeds per non-stock category (primary + reliable fallbacks)
PUBLIC_CATEGORY_FEEDS = {
    "business": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/BUSINESS?hl=en-US&gl=US&ceid=US:en", ""),
        ("cnbc_rss", "https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=10001147", "CNBC"),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/business/rss.xml", "BBC Business"),
    ],
    "markets": [
        ("cnbc_rss", "https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=20910258", "CNBC Markets"),
        ("yahoo_rss", "https://finance.yahoo.com/news/rssindex", "Yahoo Finance"),
        ("google_rss", "https://news.google.com/rss/search?q=stock+market+OR+wall+street+OR+equities+when:1d&hl=en-US&gl=US&ceid=US:en", ""),
    ],
    "tech": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/TECHNOLOGY?hl=en-US&gl=US&ceid=US:en", ""),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/technology/rss.xml", "BBC Tech"),
        ("cnbc_rss", "https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=19854910", "CNBC Tech"),
    ],
    "health": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/HEALTH?hl=en-US&gl=US&ceid=US:en", ""),
        ("npr_rss", "https://feeds.npr.org/1128/rss.xml", "NPR Health"),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/health/rss.xml", "BBC Health"),
        ("google_rss_search", "https://news.google.com/rss/search?q=health+OR+medicine+OR+medical+research+when:2d&hl=en-US&gl=US&ceid=US:en", ""),
    ],
    "all": [
        ("google_rss", "https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en", ""),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/rss.xml", "BBC News"),
    ],
    "world": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/WORLD?hl=en-US&gl=US&ceid=US:en", ""),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/world/rss.xml", "BBC World"),
    ],
    "science": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/SCIENCE?hl=en-US&gl=US&ceid=US:en", ""),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml", "BBC Science"),
    ],
    "sports": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/SPORTS?hl=en-US&gl=US&ceid=US:en", ""),
        ("espn_rss", "https://www.espn.com/espn/rss/news", "ESPN"),
    ],
    "entertainment": [
        ("google_rss", "https://news.google.com/rss/headlines/section/topic/ENTERTAINMENT?hl=en-US&gl=US&ceid=US:en", ""),
        ("bbc_rss", "https://feeds.bbci.co.uk/news/entertainment_and_arts/rss.xml", "BBC Entertainment"),
    ],
}

NEWSAPI_CATEGORY_MAP = {
    "all": "general",
    "business": "business",
    "tech": "technology",
    "markets": "business",
    "world": "general",
    "science": "science",
    "health": "health",
    "sports": "sports",
    "entertainment": "entertainment",
}

GNEWS_CATEGORY_MAP = {
    "all": "general",
    "business": "business",
    "tech": "technology",
    "markets": "business",
    "world": "world",
    "science": "science",
    "health": "health",
    "sports": "sports",
    "entertainment": "entertainment",
}

FINNHUB_CATEGORY_MAP = {
    "markets": "general",
}


def ensure_cache_dir():
    os.makedirs(CACHE_DIR, exist_ok=True)


def atomic_write_json(path, data):
    ensure_cache_dir()
    tmp = f"{path}.{os.getpid()}.tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(data, handle, ensure_ascii=False)
    os.replace(tmp, path)


def read_json(path):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except Exception:
        return None


def normalize_ticker(raw):
    if not raw:
        return ""
    cleaned = re.sub(r"\s+", "", str(raw).strip().upper())
    if re.match(r"^[A-Z0-9.=^/-]{1,20}$", cleaned):
        return cleaned
    return ""


def parse_tickers_list(raw_tickers, fallback_ticker):
    out = []
    if raw_tickers:
        for part in re.split(r"[\s,;]+", str(raw_tickers)):
            sym = normalize_ticker(part)
            if sym and sym not in out:
                out.append(sym)
                if len(out) >= 3:
                    break
    if not out:
        sym = normalize_ticker(fallback_ticker) or "NVDA"
        out.append(sym)
    return out


def normalize_category(raw):
    cat = str(raw or "business").strip().lower()
    cat = CATEGORY_ALIASES.get(cat, cat)
    return cat if cat in VALID_CATEGORIES else "business"


def strip_html(text):
    if not text:
        return ""
    unescaped = html.unescape(str(text))
    no_tags = re.sub(r"<[^>]+>", " ", unescaped)
    return re.sub(r"\s+", " ", no_tags).strip()


def parse_timestamp_ms(raw):
    if raw is None or raw == "":
        return 0
    if isinstance(raw, (int, float)):
        val = float(raw)
        if val <= 0:
            return 0
        # Seconds vs milliseconds
        return int(val * 1000) if val < 10_000_000_000 else int(val)
    text = str(raw).strip()
    if text.isdigit():
        return parse_timestamp_ms(int(text))
    try:
        parsed = email.utils.parsedate_to_datetime(text)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.timezone.utc)
        return int(parsed.timestamp() * 1000)
    except Exception:
        pass
    try:
        iso = text.replace("Z", "+00:00")
        parsed = dt.datetime.fromisoformat(iso)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.timezone.utc)
        return int(parsed.timestamp() * 1000)
    except Exception:
        return 0


def load_rate_limits():
    data = read_json(RATE_LIMIT_FILE)
    return data if isinstance(data, dict) else {}


def save_rate_limits(limits):
    try:
        atomic_write_json(RATE_LIMIT_FILE, limits)
    except Exception:
        pass


def get_rate_limit_remaining(provider):
    limits = load_rate_limits()
    entry = limits.get(provider)
    if not isinstance(entry, dict):
        return 0
    until = float(entry.get("until", 0))
    remaining = int(round(until - time.time()))
    return max(0, remaining)


def record_rate_limit(provider, retry_after_sec=None):
    limits = load_rate_limits()
    prev = limits.get(provider, {})
    strikes = int(prev.get("strikes", 0)) + 1
    if retry_after_sec and retry_after_sec > 0:
        backoff = min(int(retry_after_sec), 3600)
    else:
        backoff = min(60 * (2 ** min(strikes - 1, 5)), 1800)
    limits[provider] = {
        "until": time.time() + backoff,
        "strikes": strikes,
        "backoffSec": backoff,
    }
    save_rate_limits(limits)
    return backoff


def clear_rate_limit(provider):
    limits = load_rate_limits()
    if provider in limits:
        del limits[provider]
        save_rate_limits(limits)


class FetchError(Exception):
    def __init__(self, message, status=0, rate_limited=False, retry_after=0, offline=False, auth_error=False):
        super().__init__(message)
        self.status = status
        self.rate_limited = rate_limited
        self.retry_after = retry_after
        self.offline = offline
        self.auth_error = auth_error


def http_get(url, headers=None, timeout=DEFAULT_TIMEOUT_SEC):
    req_headers = {
        "User-Agent": UA,
        "Accept": "application/json, application/rss+xml, application/xml, text/xml;q=0.9, */*;q=0.8",
    }
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as exc:
        retry_after = 0
        raw_retry = exc.headers.get("Retry-After") if exc.headers else None
        if raw_retry and str(raw_retry).isdigit():
            retry_after = int(raw_retry)
        if exc.code == 429:
            raise FetchError(
                "Rate limited (HTTP 429)",
                status=429,
                rate_limited=True,
                retry_after=retry_after,
            )
        if exc.code in (401, 403):
            raise FetchError(
                f"API key rejected (HTTP {exc.code})",
                status=exc.code,
                auth_error=True,
            )
        raise FetchError(f"HTTP {exc.code}", status=exc.code)
    except urllib.error.URLError as exc:
        raise FetchError(f"Network unavailable ({exc.reason})", offline=True)
    except TimeoutError:
        raise FetchError("Request timed out", offline=True)
    except OSError as exc:
        raise FetchError(f"Connection error ({exc})", offline=True)


def make_article(title, url, source="", published_ms=0, summary="", category="", ticker="", image="", provider=""):
    clean_title = strip_html(title)
    clean_url = str(url or "").strip()
    if not clean_title or not clean_url:
        return None
    # Google News RSS often appends " - Publisher" to titles
    clean_source = strip_html(source)
    if not clean_source and " - " in clean_title:
        parts = clean_title.rsplit(" - ", 1)
        if len(parts[1]) <= 45:
            clean_title, clean_source = parts[0].strip(), parts[1].strip()
    elif clean_source and clean_title.endswith(f" - {clean_source}"):
        clean_title = clean_title[: -(len(clean_source) + 3)].strip()

    clean_summary = strip_html(summary)
    if clean_summary.lower() == clean_title.lower():
        clean_summary = ""
    if len(clean_summary) > 220:
        clean_summary = clean_summary[:217].rstrip() + "..."

    return {
        "title": clean_title,
        "url": clean_url,
        "source": clean_source or "News",
        "publishedMs": int(published_ms or 0),
        "summary": clean_summary,
        "category": category,
        "ticker": ticker,
        "image": str(image or "").strip(),
        "provider": provider,
    }


def dedupe_and_sort(items, limit):
    seen_urls = set()
    seen_titles = set()
    cleaned = []
    for item in items:
        if not item:
            continue
        url_key = item["url"].split("?", 1)[0].rstrip("/").lower()
        title_key = re.sub(r"[^a-z0-9]+", "", item["title"].lower())[:72]
        if url_key in seen_urls or (title_key and title_key in seen_titles):
            continue
        seen_urls.add(url_key)
        if title_key:
            seen_titles.add(title_key)
        cleaned.append(item)
    cleaned.sort(key=lambda x: x.get("publishedMs", 0), reverse=True)
    return cleaned[:limit]


def parse_rss(xml_text, category="", ticker="", provider="rss", default_source=""):
    articles = []
    root = ET.fromstring(xml_text)

    # Standard RSS 2.0 <item>
    channel_items = root.findall(".//item")
    for item in channel_items:
        title = item.findtext("title") or ""
        link = item.findtext("link") or ""
        pub = (
            item.findtext("pubDate")
            or item.findtext("{http://purl.org/dc/elements/1.1/}date")
            or ""
        )
        desc = item.findtext("description") or ""
        src_el = item.find("source")
        source = src_el.text if src_el is not None and src_el.text else default_source
        if not source and provider == "yahoo_rss":
            source = "Yahoo Finance"
        art = make_article(
            title=title,
            url=link,
            source=source,
            published_ms=parse_timestamp_ms(pub),
            summary=desc,
            category=category,
            ticker=ticker,
            provider=provider,
        )
        if art:
            articles.append(art)

    # Atom <entry> fallback
    if not articles:
        atom_ns = "{http://www.w3.org/2005/Atom}"
        for entry in root.findall(f".//{atom_ns}entry"):
            title = entry.findtext(f"{atom_ns}title") or ""
            link_el = entry.find(f"{atom_ns}link")
            link = (link_el.attrib.get("href") if link_el is not None else "") or ""
            pub = (
                entry.findtext(f"{atom_ns}updated")
                or entry.findtext(f"{atom_ns}published")
                or ""
            )
            desc = (
                entry.findtext(f"{atom_ns}summary")
                or entry.findtext(f"{atom_ns}content")
                or ""
            )
            art = make_article(
                title=title,
                url=link,
                source=default_source,
                published_ms=parse_timestamp_ms(pub),
                summary=desc,
                category=category,
                ticker=ticker,
                provider=provider,
            )
            if art:
                articles.append(art)

    return articles


def fetch_newsapi_category(category, limit, api_key):
    api_cat = NEWSAPI_CATEGORY_MAP.get(category, "general")
    params = urllib.parse.urlencode(
        {"country": "us", "category": api_cat, "pageSize": min(limit, 30)}
    )
    url = f"https://newsapi.org/v2/top-headlines?{params}"
    raw = http_get(url, headers={"X-Api-Key": api_key})
    data = json.loads(raw)
    if data.get("status") != "ok":
        code = str(data.get("code", ""))
        msg = data.get("message") or "NewsAPI error"
        if code in ("rateLimited", "maximumResultsReached"):
            raise FetchError(msg, status=429, rate_limited=True)
        if code in ("apiKeyInvalid", "apiKeyDisabled", "apiKeyExhausted"):
            raise FetchError(msg, status=401, auth_error=True)
        raise FetchError(msg)
    out = []
    for row in data.get("articles", []):
        title = row.get("title") or ""
        if title == "[Removed]":
            continue
        art = make_article(
            title=title,
            url=row.get("url"),
            source=(row.get("source") or {}).get("name", "NewsAPI"),
            published_ms=parse_timestamp_ms(row.get("publishedAt")),
            summary=row.get("description") or "",
            category=category,
            ticker="",
            image=row.get("urlToImage") or "",
            provider="newsapi",
        )
        if art:
            out.append(art)
    return dedupe_and_sort(out, limit)


def fetch_gnews_category(category, limit, api_key):
    topic = GNEWS_CATEGORY_MAP.get(category, "general")
    params = urllib.parse.urlencode(
        {"category": topic, "lang": "en", "max": min(limit, 20), "apikey": api_key}
    )
    url = f"https://gnews.io/api/v4/top-headlines?{params}"
    raw = http_get(url)
    data = json.loads(raw)
    out = []
    for row in data.get("articles", []):
        art = make_article(
            title=row.get("title"),
            url=row.get("url"),
            source=(row.get("source") or {}).get("name", "GNews"),
            published_ms=parse_timestamp_ms(row.get("publishedAt")),
            summary=row.get("description") or "",
            category=category,
            ticker="",
            image=row.get("image") or "",
            provider="gnews",
        )
        if art:
            out.append(art)
    return dedupe_and_sort(out, limit)


def fetch_finnhub_category(category, limit, api_key):
    fh_cat = FINNHUB_CATEGORY_MAP.get(category, "general")
    params = urllib.parse.urlencode({"category": fh_cat, "token": api_key})
    url = f"https://finnhub.io/api/v1/news?{params}"
    raw = http_get(url)
    rows = json.loads(raw)
    if not isinstance(rows, list):
        raise FetchError("Unexpected Finnhub response")
    out = []
    for row in rows:
        art = make_article(
            title=row.get("headline"),
            url=row.get("url"),
            source=row.get("source") or "Finnhub",
            published_ms=parse_timestamp_ms(row.get("datetime")),
            summary=row.get("summary") or "",
            category=category,
            ticker="",
            image=row.get("image") or "",
            provider="finnhub",
        )
        if art:
            out.append(art)
    return dedupe_and_sort(out, limit)


def fetch_public_rss_feed(category, url, limit, provider_name="rss", default_source=""):
    raw = http_get(url)
    items = dedupe_and_sort(
        parse_rss(raw, category=category, ticker="", provider=provider_name, default_source=default_source),
        limit,
    )
    if not items:
        raise FetchError(f"No items returned by {provider_name}")
    return items


def fetch_hackernews_tech(limit):
    url = f"https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage={min(limit, 30)}"
    raw = http_get(url)
    data = json.loads(raw)
    out = []
    for hit in data.get("hits", []):
        title = hit.get("title") or ""
        oid = hit.get("objectID") or ""
        link = hit.get("url") or (f"https://news.ycombinator.com/item?id={oid}" if oid else "")
        pts = hit.get("points") or 0
        comments = hit.get("num_comments") or 0
        summary = f"{pts} points · {comments} comments on Hacker News" if pts else ""
        art = make_article(
            title=title,
            url=link,
            source="Hacker News",
            published_ms=parse_timestamp_ms(hit.get("created_at_i") or hit.get("created_at")),
            summary=summary,
            category="tech",
            ticker="",
            provider="hackernews",
        )
        if art:
            out.append(art)
    items = dedupe_and_sort(out, limit)
    if not items:
        raise FetchError("No Hacker News items")
    return items


def ticker_query_symbol(ticker):
    """Map Binance bStock symbols (e.g. NVDAB-USD -> NVDA) for news lookup while preserving display ticker."""
    sym = normalize_ticker(ticker)
    if sym.endswith("B-USD") and len(sym) >= 7:
        base = sym[:-5]
        if base.isalpha() and 1 <= len(base) <= 5:
            return base
    return sym


def ticker_google_query(ticker):
    qsym = ticker_query_symbol(ticker)
    if qsym.endswith("-USD") and len(qsym) > 4:
        base = qsym[:-4]
        return f"{base} crypto OR cryptocurrency when:3d"
    if qsym.endswith("-USDT") and len(qsym) > 5:
        base = qsym[:-5]
        return f"{base} crypto OR cryptocurrency when:3d"
    return f"{qsym} stock when:3d"


def fetch_finnhub_ticker(ticker, limit, api_key):
    qsym = ticker_query_symbol(ticker)
    today = dt.datetime.now(dt.timezone.utc).date()
    from_date = (today - dt.timedelta(days=7)).isoformat()
    to_date = today.isoformat()
    params = urllib.parse.urlencode(
        {"symbol": qsym, "from": from_date, "to": to_date, "token": api_key}
    )
    url = f"https://finnhub.io/api/v1/company-news?{params}"
    raw = http_get(url)
    rows = json.loads(raw)
    if not isinstance(rows, list):
        raise FetchError("Unexpected Finnhub company-news response")
    out = []
    for row in rows:
        art = make_article(
            title=row.get("headline"),
            url=row.get("url"),
            source=row.get("source") or "Finnhub",
            published_ms=parse_timestamp_ms(row.get("datetime")),
            summary=row.get("summary") or "",
            category="stocks",
            ticker=ticker,
            image=row.get("image") or "",
            provider="finnhub",
        )
        if art:
            out.append(art)
    items = dedupe_and_sort(out, limit)
    if not items:
        raise FetchError(f"No Finnhub news for {ticker}")
    return items


def fetch_yahoo_ticker(ticker, limit):
    qsym = ticker_query_symbol(ticker)
    enc = urllib.parse.quote(qsym)
    url = f"https://query2.finance.yahoo.com/v1/finance/search?q={enc}&quotesCount=0&newsCount={min(limit, 20)}"
    raw = http_get(url)
    data = json.loads(raw)
    out = []
    for row in data.get("news", []):
        thumb = ""
        resolutions = (row.get("thumbnail") or {}).get("resolutions") or []
        if resolutions:
            thumb = resolutions[0].get("url") or ""
        art = make_article(
            title=row.get("title"),
            url=row.get("link"),
            source=row.get("publisher") or "Yahoo Finance",
            published_ms=parse_timestamp_ms(row.get("providerPublishTime")),
            summary="",
            category="stocks",
            ticker=ticker,
            image=thumb,
            provider="yahoo",
        )
        if art:
            out.append(art)
    items = dedupe_and_sort(out, limit)
    if not items:
        raise FetchError(f"No Yahoo news for {ticker}")
    return items


def fetch_yahoo_rss_ticker(ticker, limit):
    qsym = ticker_query_symbol(ticker)
    params = urllib.parse.urlencode({"s": qsym, "region": "US", "lang": "en-US"})
    url = f"https://feeds.finance.yahoo.com/rss/2.0/headline?{params}"
    raw = http_get(url)
    items = dedupe_and_sort(
        parse_rss(raw, category="stocks", ticker=ticker, provider="yahoo_rss", default_source="Yahoo Finance"),
        limit,
    )
    if not items:
        raise FetchError(f"No Yahoo RSS news for {ticker}")
    return items


def fetch_google_rss_ticker(ticker, limit):
    query = urllib.parse.quote(ticker_google_query(ticker))
    url = f"https://news.google.com/rss/search?q={query}&hl=en-US&gl=US&ceid=US:en"
    raw = http_get(url)
    items = dedupe_and_sort(
        parse_rss(raw, category="stocks", ticker=ticker, provider="rss"),
        limit,
    )
    if not items:
        raise FetchError(f"No Google RSS news for {ticker}")
    return items


def resolve_api_keys():
    return {
        "finnhub": os.environ.get("FINNHUB_API_KEY", "").strip(),
        "newsapi": (os.environ.get("NEWSAPI_KEY") or os.environ.get("NEWS_API_KEY") or "").strip(),
        "gnews": os.environ.get("GNEWS_API_KEY", "").strip(),
    }


def cache_path_for(kind, ident, provider="auto"):
    safe_ident = re.sub(r"[^a-zA-Z0-9._-]+", "_", ident)
    safe_prov = re.sub(r"[^a-zA-Z0-9._-]+", "_", provider or "auto")
    return os.path.join(CACHE_DIR, f"{kind}_{safe_prov}_{safe_ident}.json")


def try_providers(provider_chain, cache_path, ttl_sec, force):
    now = time.time()
    cached = read_json(cache_path)
    if isinstance(cached, dict):
        fetched_at = float(cached.get("fetchedAt", 0))
        age = now - fetched_at
        if not force and age < ttl_sec and cached.get("items"):
            return {
                "ok": True,
                "items": cached.get("items", []),
                "provider": cached.get("provider", "cache"),
                "fetchedAtMs": int(fetched_at * 1000),
                "fromCache": True,
                "stale": False,
                "offline": False,
                "rateLimited": False,
                "retryAfterSec": 0,
                "notice": "",
                "error": "",
            }
        if force and age < MIN_FORCE_INTERVAL_SEC and cached.get("items"):
            return {
                "ok": True,
                "items": cached.get("items", []),
                "provider": cached.get("provider", "cache"),
                "fetchedAtMs": int(fetched_at * 1000),
                "fromCache": True,
                "stale": False,
                "offline": False,
                "rateLimited": False,
                "retryAfterSec": max(1, int(round(MIN_FORCE_INTERVAL_SEC - age))),
                "notice": f"Using recent cache (cooldown {max(1, int(round(MIN_FORCE_INTERVAL_SEC - age)))}s)",
                "error": "",
            }

    notices = []
    last_error = ""
    saw_offline = False
    saw_rate_limit = False
    max_retry_after = 0

    for name, fn in provider_chain:
        remaining = get_rate_limit_remaining(name)
        if remaining > 0:
            saw_rate_limit = True
            max_retry_after = max(max_retry_after, remaining)
            notices.append(f"{name} rate-limited ({remaining}s remaining)")
            continue
        try:
            items = fn()
            if not items:
                notices.append(f"{name}: empty feed")
                continue
            clear_rate_limit(name)
            payload = {
                "fetchedAt": now,
                "provider": name,
                "items": items,
            }
            try:
                atomic_write_json(cache_path, payload)
            except Exception:
                pass
            return {
                "ok": True,
                "items": items,
                "provider": name,
                "fetchedAtMs": int(now * 1000),
                "fromCache": False,
                "stale": False,
                "offline": False,
                "rateLimited": False,
                "retryAfterSec": 0,
                "notice": "; ".join(notices),
                "error": "",
            }
        except FetchError as exc:
            last_error = str(exc)
            if exc.rate_limited:
                backoff = record_rate_limit(name, exc.retry_after)
                saw_rate_limit = True
                max_retry_after = max(max_retry_after, backoff)
                notices.append(f"{name} rate-limited; retrying in {backoff}s")
            elif exc.auth_error:
                notices.append(f"{name}: {exc}")
            elif exc.offline:
                saw_offline = True
                notices.append(f"{name}: offline")
            else:
                notices.append(f"{name}: {exc}")
        except Exception as exc:
            last_error = str(exc)
            notices.append(f"{name}: parse error")

    # Fallback to stale cache if available
    if isinstance(cached, dict) and cached.get("items"):
        fetched_at = float(cached.get("fetchedAt", 0))
        return {
            "ok": True,
            "items": cached.get("items", []),
            "provider": cached.get("provider", "cache"),
            "fetchedAtMs": int(fetched_at * 1000),
            "fromCache": True,
            "stale": True,
            "offline": saw_offline,
            "rateLimited": saw_rate_limit,
            "retryAfterSec": max_retry_after,
            "notice": "; ".join(notices),
            "error": last_error or "Showing cached headlines",
        }

    return {
        "ok": False,
        "items": [],
        "provider": "none",
        "fetchedAtMs": 0,
        "fromCache": False,
        "stale": True,
        "offline": saw_offline,
        "rateLimited": saw_rate_limit,
        "retryAfterSec": max_retry_after,
        "notice": "; ".join(notices),
        "error": last_error or "Unable to fetch news",
    }


def append_public_category_fallbacks(chain, category, limit):
    feeds = PUBLIC_CATEGORY_FEEDS.get(category, PUBLIC_CATEGORY_FEEDS["business"])
    for idx, (prov_name, url, default_src) in enumerate(feeds):
        label = prov_name if idx == 0 else f"{prov_name}_{idx}"
        chain.append(
            (
                label,
                lambda c=category, u=url, l=limit, p=prov_name, ds=default_src: fetch_public_rss_feed(
                    c, u, l, p, ds
                ),
            )
        )
    if category == "tech":
        chain.append(("hackernews", lambda l=limit: fetch_hackernews_tech(l)))


def build_category_chain(category, limit, preferred, keys):
    chain = []
    if preferred == "newsapi":
        if keys["newsapi"]:
            chain.append(("newsapi", lambda: fetch_newsapi_category(category, limit, keys["newsapi"])))
        append_public_category_fallbacks(chain, category, limit)
    elif preferred == "gnews":
        if keys["gnews"]:
            chain.append(("gnews", lambda: fetch_gnews_category(category, limit, keys["gnews"])))
        append_public_category_fallbacks(chain, category, limit)
    elif preferred == "finnhub":
        if keys["finnhub"] and category in FINNHUB_CATEGORY_MAP:
            chain.append(("finnhub", lambda: fetch_finnhub_category(category, limit, keys["finnhub"])))
        append_public_category_fallbacks(chain, category, limit)
    elif preferred == "rss":
        append_public_category_fallbacks(chain, category, limit)
    else:  # auto
        if keys["newsapi"]:
            chain.append(("newsapi", lambda: fetch_newsapi_category(category, limit, keys["newsapi"])))
        if keys["gnews"]:
            chain.append(("gnews", lambda: fetch_gnews_category(category, limit, keys["gnews"])))
        if keys["finnhub"] and category in FINNHUB_CATEGORY_MAP:
            chain.append(("finnhub", lambda: fetch_finnhub_category(category, limit, keys["finnhub"])))
        append_public_category_fallbacks(chain, category, limit)
    return chain


def build_ticker_chain(ticker, limit, preferred, keys):
    chain = []
    if preferred == "finnhub":
        if keys["finnhub"]:
            chain.append(("finnhub", lambda: fetch_finnhub_ticker(ticker, limit, keys["finnhub"])))
        chain.append(("yahoo", lambda: fetch_yahoo_ticker(ticker, limit)))
        chain.append(("yahoo_rss", lambda: fetch_yahoo_rss_ticker(ticker, limit)))
        chain.append(("rss", lambda: fetch_google_rss_ticker(ticker, limit)))
    elif preferred == "rss":
        chain.append(("yahoo_rss", lambda: fetch_yahoo_rss_ticker(ticker, limit)))
        chain.append(("rss", lambda: fetch_google_rss_ticker(ticker, limit)))
    else:
        if keys["finnhub"]:
            chain.append(("finnhub", lambda: fetch_finnhub_ticker(ticker, limit, keys["finnhub"])))
        chain.append(("yahoo", lambda: fetch_yahoo_ticker(ticker, limit)))
        chain.append(("yahoo_rss", lambda: fetch_yahoo_rss_ticker(ticker, limit)))
        chain.append(("rss", lambda: fetch_google_rss_ticker(ticker, limit)))
    return chain


def merge_multi_ticker_results(per_symbol_results, total_limit):
    if not per_symbol_results:
        return {
            "ok": False,
            "items": [],
            "provider": "none",
            "fetchedAtMs": 0,
            "fromCache": False,
            "stale": True,
            "offline": False,
            "rateLimited": False,
            "retryAfterSec": 0,
            "notice": "",
            "error": "No stock tickers selected",
        }
    if len(per_symbol_results) == 1:
        res = dict(per_symbol_results[0])
        res["items"] = res.get("items", [])[:total_limit]
        return res

    # Balanced round-robin take before final recency sort so all selected stocks are represented
    per_cap = max(4, (total_limit + len(per_symbol_results) - 1) // len(per_symbol_results) + 2)
    combined = []
    for res in per_symbol_results:
        combined.extend(res.get("items", [])[:per_cap])
    merged_items = dedupe_and_sort(combined, total_limit)

    providers = []
    notices = []
    errors = []
    fetched_ms = 0
    any_ok = False
    any_live_ok = False
    all_from_cache = True
    any_stale = False
    any_offline = False
    any_rate_limited = False
    max_retry = 0

    for res in per_symbol_results:
        if res.get("ok"):
            any_ok = True
            if not res.get("stale") and not res.get("offline"):
                any_live_ok = True
        prov = res.get("provider") or ""
        if prov and prov not in ("none", "disabled") and prov not in providers:
            providers.append(prov)
        fetched_ms = max(fetched_ms, int(res.get("fetchedAtMs") or 0))
        if not res.get("fromCache"):
            all_from_cache = False
        if res.get("stale"):
            any_stale = True
        if res.get("offline"):
            any_offline = True
        if res.get("rateLimited"):
            any_rate_limited = True
        max_retry = max(max_retry, int(res.get("retryAfterSec") or 0))
        if res.get("notice"):
            notices.append(res["notice"])
        if res.get("error"):
            errors.append(res["error"])

    return {
        "ok": any_ok and len(merged_items) > 0,
        "items": merged_items,
        "provider": providers[0] if providers else "none",
        "fetchedAtMs": fetched_ms,
        "fromCache": all_from_cache,
        "stale": any_stale,
        "offline": any_offline and not any_live_ok,
        "rateLimited": any_rate_limited,
        "retryAfterSec": max_retry,
        "notice": "; ".join(dict.fromkeys(notices)),
        "error": errors[0] if ((not any_live_ok) and errors) else "",
    }


def main():
    parser = argparse.ArgumentParser(description="Fetch categorized and stock-ticker news headlines.")
    parser.add_argument("--category", default="business")
    parser.add_argument("--ticker", default="NVDA")
    parser.add_argument("--tickers", default="")
    parser.add_argument("--track-stock", action="store_true")
    parser.add_argument("--provider", default="auto", choices=["auto", "rss", "finnhub", "newsapi", "gnews"])
    parser.add_argument("--limit", type=int, default=20)
    parser.add_argument("--ticker-limit", type=int, default=12)
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--cache-only", action="store_true")
    args = parser.parse_args()

    category = normalize_category(args.category)
    tickers = parse_tickers_list(args.tickers, args.ticker)
    primary_ticker = tickers[0]
    tickers_key = ",".join(tickers)
    want_ticker_feed = args.track_stock or (category == "stocks")
    limit = max(5, min(args.limit, 40))
    ticker_limit = max(4, min(args.ticker_limit, 30))
    if category == "stocks":
        ticker_limit = max(ticker_limit, limit)
    keys = resolve_api_keys()

    cat_cache = cache_path_for("category", category, args.provider)

    if args.cache_only:
        cat_data = (read_json(cat_cache) or {}) if category != "stocks" else {}
        if want_ticker_feed:
            per_sym_cache = []
            per_sym_cap = max(4, (ticker_limit + len(tickers) - 1) // len(tickers) + 2)
            for sym in tickers:
                t_data = read_json(cache_path_for("ticker", sym, args.provider)) or {}
                t_items = t_data.get("items", [])[:per_sym_cap]
                t_fetched = float(t_data.get("fetchedAt", 0))
                per_sym_cache.append(
                    {
                        "ok": bool(t_items),
                        "items": t_items,
                        "provider": t_data.get("provider", "cache"),
                        "fetchedAtMs": int(t_fetched * 1000),
                        "fromCache": True,
                        "stale": (time.time() - t_fetched) > TICKER_TTL_SEC,
                        "offline": False,
                        "rateLimited": False,
                        "retryAfterSec": 0,
                        "notice": "",
                        "error": "",
                    }
                )
            tick_feed_out = merge_multi_ticker_results(per_sym_cache, ticker_limit)
        else:
            tick_feed_out = {
                "ok": False,
                "items": [],
                "provider": "disabled",
                "fetchedAtMs": 0,
                "fromCache": True,
                "stale": False,
                "offline": False,
                "rateLimited": False,
                "retryAfterSec": 0,
                "notice": "",
                "error": "",
            }

        out = {
            "category": category,
            "ticker": primary_ticker,
            "tickers": tickers,
            "tickersKey": tickers_key,
            "generatedMs": int(time.time() * 1000),
            "configuredKeys": {k: bool(v) for k, v in keys.items()},
            "categoryFeed": {
                "ok": bool(cat_data.get("items")),
                "items": cat_data.get("items", [])[:limit],
                "provider": cat_data.get("provider", "cache") if category != "stocks" else "stocks",
                "fetchedAtMs": int(float(cat_data.get("fetchedAt", 0)) * 1000),
                "fromCache": True,
                "stale": (time.time() - float(cat_data.get("fetchedAt", 0))) > CATEGORY_TTL_SEC if category != "stocks" else False,
                "offline": False,
                "rateLimited": False,
                "retryAfterSec": 0,
                "notice": "",
                "error": "",
            },
            "tickerFeed": tick_feed_out,
        }
        print(json.dumps(out, ensure_ascii=False))
        return 0

    if category == "stocks":
        cat_result = {
            "ok": True,
            "items": [],
            "provider": "stocks",
            "fetchedAtMs": 0,
            "fromCache": False,
            "stale": False,
            "offline": False,
            "rateLimited": False,
            "retryAfterSec": 0,
            "notice": "",
            "error": "",
        }
    else:
        cat_chain = build_category_chain(category, limit, args.provider, keys)
        cat_result = try_providers(cat_chain, cat_cache, CATEGORY_TTL_SEC, args.force)

    if want_ticker_feed:
        per_sym_limit = max(6, (ticker_limit + len(tickers) - 1) // len(tickers) + 2)
        per_sym_results = []
        for sym in tickers:
            t_cache = cache_path_for("ticker", sym, args.provider)
            t_chain = build_ticker_chain(sym, per_sym_limit, args.provider, keys)
            per_sym_results.append(try_providers(t_chain, t_cache, TICKER_TTL_SEC, args.force))
        tick_result = merge_multi_ticker_results(per_sym_results, ticker_limit)
    else:
        tick_result = {
            "ok": True,
            "items": [],
            "provider": "disabled",
            "fetchedAtMs": 0,
            "fromCache": False,
            "stale": False,
            "offline": False,
            "rateLimited": False,
            "retryAfterSec": 0,
            "notice": "",
            "error": "",
        }

    out = {
        "category": category,
        "ticker": primary_ticker,
        "tickers": tickers,
        "tickersKey": tickers_key,
        "generatedMs": int(time.time() * 1000),
        "configuredKeys": {k: bool(v) for k, v in keys.items()},
        "categoryFeed": cat_result,
        "tickerFeed": tick_result,
    }
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
