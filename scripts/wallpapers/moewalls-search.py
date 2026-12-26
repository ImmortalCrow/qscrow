#!/usr/bin/env python3
"""Keyless MoeWalls video search.

MoeWalls is a WordPress site whose /wp/v2/posts feed is restricted, but its
public search, tag and category pages are readable.  This prints one compact
JSON object per wallpaper so QML can consume it with SplitParser.  Only public
pages and /wp-content/uploads/** are requested; /download* is never touched.
"""

import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://moewalls.com"
# The green "Download Wallpaper" button resolves to this host. Preview files
# are 1280x720; this endpoint returns the original (usually 4K) MP4.
DOWNLOAD_BASE = "https://go.moewalls.com"
UA = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker"
CACHE = os.path.expanduser("~/.cache/end4-pC/moewalls")
CACHE_TTL = 86400
MAX_RETRIES = 3
_last_fetch = [0.0]


def build_url(query: str, page: int) -> str:
    q = str(query or "").strip()
    n = max(1, int(page or 1))
    page_part = "" if n == 1 else f"page/{n}/"
    if q.startswith("#"):
        tag = urllib.parse.quote(q[1:].strip(), safe="")
        return f"{BASE}/tag/{tag}/{page_part}"
    if not q:
        return f"{BASE}/category/anime/{page_part}"
    encoded = urllib.parse.quote(q, safe="")
    if n == 1:
        return f"{BASE}/?s={encoded}"
    return f"{BASE}/page/{n}/?s={encoded}"


def preview_url(thumb_url: str) -> str:
    match = re.match(
        r"^https://moewalls\.com/wp-content/uploads/(\d{4})/\d{2}/(.+)-thumb(?:-\d+x\d+)?\.(?:jpe?g|png)$",
        str(thumb_url or ""), re.I,
    )
    if not match:
        return ""
    year, name = match.groups()
    return f"{BASE}/wp-content/uploads/preview/{year}/{name}-preview.webm"


def _abs_url(url: str) -> str:
    url = str(url or "").strip()
    if not url:
        return ""
    if url.startswith("//"):
        return "https:" + url
    if url.startswith("/"):
        return BASE + url
    return url


def parse_detail(html: str) -> dict:
    text = str(html or "")
    video = ""
    source = ""
    download = ""
    source_match = re.search(
        r'<source\b[^>]*\bsrc=["\']([^"\']+\.(?:webm|mp4)[^"\']*)["\']', text, re.I)
    if source_match:
        video = _abs_url(source_match.group(1))
    link_match = re.search(
        r'<a\b[^>]*\bhref=["\']([^"\']+)["\'][^>]*>\s*Source\s*</a>', text, re.I)
    if link_match:
        candidate = _abs_url(link_match.group(1))
        if candidate.startswith("http") and "moewalls.com" not in urllib.parse.urlparse(candidate).netloc:
            source = candidate
    # The Download Wallpaper anchor carries the token the site's own button
    # forwards to go.moewalls.com; that response is the original-resolution MP4.
    button = re.search(r'<a\b[^>]*\bid=["\']moe-download["\'][^>]*>', text, re.I)
    if button:
        token = re.search(r'\bdata-url=["\']([^"\']+)["\']', button.group(0), re.I)
        if token:
            download = f"{DOWNLOAD_BASE}/download.php?video={token.group(1)}"
    return {"video": video, "source": source, "download": download}


def parse_last_page(html: str) -> int:
    """The site exposes the last page in its pager, not a total item count.

    A category page links 1..4, an ellipsis and the last page (for example
    /category/anime/page/319/); search pages use /page/<n>/?s=<query>. The
    highest page number in the pager is the number the page field must accept.
    """
    text = str(html or "")
    match = re.search(
        r'<div\b[^>]*class=["\'][^"\']*\bpagination\b[^"\']*["\'][^>]*>(.*?)</div>',
        text, re.I | re.S,
    )
    scope = match.group(1) if match else text
    pages = [int(number) for number in re.findall(r"/page/(\d+)/", scope)]
    current = re.search(r'page-numbers\s+current[^>]*>\s*(\d+)\s*<', scope, re.I)
    if current:
        pages.append(int(current.group(1)))
    return max(pages) if pages else 1


def parse_cards(html: str) -> list:
    text = str(html or "")
    cards = []
    seen = set()
    for match in re.finditer(
        r'<a\b[^>]*\bhref=["\']([^"\']+-live-wallpaper/)["\'][^>]*>(.*?)</a>',
        text, re.I | re.S,
    ):
        url = _abs_url(match.group(1))
        if url in seen:
            continue
        seen.add(url)
        body = match.group(2)
        thumb = ""
        # Do not fetch the 1920w original for a ~300px cell. srcset usually
        # offers 364w/728w/1920w; take the smallest one that is still sharp on
        # a 2x display, and only fall back to the largest if none is available.
        srcset = re.search(r'\bsrcset=["\']([^"\']+)["\']', body, re.I)
        candidates = []
        if srcset:
            for entry in srcset.group(1).split(","):
                parts = entry.strip().split()
                if not parts:
                    continue
                candidate = _abs_url(parts[0])
                if not re.search(r"-thumb(?:-\d+x\d+)?\.(?:jpe?g|png)$", candidate, re.I):
                    continue
                width = int(parts[1][:-1]) if len(parts) > 1 and parts[1].endswith("w") and parts[1][:-1].isdigit() else 0
                candidates.append((width, candidate))
        sized = [entry for entry in candidates if entry[0] > 0]
        if sized:
            preferred = [entry for entry in sized if entry[0] >= 600]
            thumb = min(preferred or sized, key=lambda entry: entry[0])[1]
        elif candidates:
            thumb = candidates[0][1]
        if not thumb:
            src = re.search(r'\bsrc=["\']([^"\']+-thumb(?:-\d+x\d+)?\.(?:jpe?g|png))["\']', body, re.I)
            if src:
                thumb = _abs_url(src.group(1))
        slug = urllib.parse.urlparse(url).path.rstrip("/").split("/")[-1]
        title = re.sub(r"-live-wallpaper$", "", slug).replace("-", " ").strip()
        cards.append({
            "id": hashlib.md5(url.encode()).hexdigest()[:12],
            "thumb": thumb,
            "video": preview_url(thumb),
            "title": title,
            "url": url,
            "source": "",
        })
    return cards


def fetch_text(url: str) -> str:
    os.makedirs(CACHE, exist_ok=True)
    cache_file = os.path.join(CACHE, hashlib.md5(url.encode()).hexdigest() + ".html")
    if os.path.exists(cache_file) and time.time() - os.path.getmtime(cache_file) < CACHE_TTL:
        with open(cache_file, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read()
    delay = _last_fetch[0] + 1.0 - time.monotonic()
    if delay > 0:
        time.sleep(delay)
    request = urllib.request.Request(url, headers={
        "User-Agent": UA,
        "Referer": BASE + "/",
    })
    for attempt in range(MAX_RETRIES):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                body = response.read().decode("utf-8", "replace")
            _last_fetch[0] = time.monotonic()
            with open(cache_file, "w", encoding="utf-8") as handle:
                handle.write(body)
            return body
        except urllib.error.HTTPError as error:
            if error.code not in (429, 500, 502, 503, 504) or attempt == MAX_RETRIES - 1:
                raise
            time.sleep(2 ** attempt)
        except urllib.error.URLError:
            if attempt == MAX_RETRIES - 1:
                raise
            time.sleep(2 ** attempt)
    return ""


def main(argv: list) -> int:
    if len(argv) > 2 and argv[1] == "--detail":
        try:
            html = fetch_text(_abs_url(argv[2]))
        except (urllib.error.URLError, OSError, ValueError) as error:
            print(f"moewalls-search: {error}", file=sys.stderr)
            return 1
        print(json.dumps(parse_detail(html), separators=(",", ":")), flush=True)
        return 0

    query = argv[1] if len(argv) > 1 else ""
    page = int(argv[2]) if len(argv) > 2 else 1
    try:
        html = fetch_text(build_url(query, page))
    except (urllib.error.URLError, OSError, ValueError) as error:
        print(f"moewalls-search: {error}", file=sys.stderr)
        return 1
    # The pager needs the site's real last page. Emit it as a meta line before
    # the cards; the QML service consumes it and does not append it.
    print(json.dumps(
        {"meta": {"page": page, "lastPage": parse_last_page(html)}},
        separators=(",", ":"),
    ), flush=True)
    # Emit every parsed card immediately. Probing each preview URL here cost
    # one throttled request per card (~20 s for a 16-card page) and made the
    # grid rebuild over and over while results trickled in. The detail page
    # is fetched on demand by --detail when a card is actually applied.
    for card in parse_cards(html):
        print(json.dumps(card, separators=(",", ":")), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
