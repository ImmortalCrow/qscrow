#!/usr/bin/env python3
"""Lightweight keyless DuckDuckGo web search helper for qscrow AI tools."""

import html
import json
import re
import sys
import urllib.parse
import urllib.request


def strip_tags(raw: str) -> str:
    text = re.sub(r"<[^>]+>", " ", raw)
    text = html.unescape(text)
    return re.sub(r"\s+", " ", text).strip()


def extract_ddg_url(href: str) -> str:
    if "uddg=" in href:
        qs = urllib.parse.parse_qs(urllib.parse.urlparse(href).query)
        if "uddg" in qs and qs["uddg"]:
            return qs["uddg"][0]
    if href.startswith("//"):
        return "https:" + href
    return href


def search_ddg(query: str, max_results: int = 5):
    encoded = urllib.parse.urlencode({"q": query})
    url = f"https://html.duckduckgo.com/html/?{encoded}"
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64; rv:132.0) Gecko/20100101 Firefox/132.0",
            "Accept-Language": "en-US,en;q=0.9",
        },
    )
    with urllib.request.urlopen(req, timeout=12) as resp:
        body = resp.read().decode("utf-8", errors="replace")

    results = []
    # Match result links and snippets from DuckDuckGo HTML endpoint
    title_matches = list(
        re.finditer(
            r'<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
            body,
            re.S | re.I,
        )
    )
    snippet_matches = list(
        re.finditer(
            r'<(?:a|div)[^>]*class="result__snippet"[^>]*>(.*?)</(?:a|div)>',
            body,
            re.S | re.I,
        )
    )

    for idx, match in enumerate(title_matches[:max_results]):
        href = extract_ddg_url(html.unescape(match.group(1)))
        title = strip_tags(match.group(2))
        snippet = strip_tags(snippet_matches[idx].group(1)) if idx < len(snippet_matches) else ""
        if title or href:
            results.append({"title": title, "url": href, "snippet": snippet})

    return results


def main():
    query = " ".join(sys.argv[1:]).strip()
    if not query:
        print("Error: empty search query")
        sys.exit(1)

    try:
        results = search_ddg(query, max_results=5)
    except Exception as exc:
        print(f"Search failed: {exc}")
        sys.exit(0)

    if not results:
        print(f"No web results found for: {query}")
        return

    lines = [f"Web search results for: {query}\n"]
    for i, item in enumerate(results, 1):
        lines.append(f"{i}. {item['title']}")
        lines.append(f"   URL: {item['url']}")
        if item["snippet"]:
            lines.append(f"   {item['snippet']}")
        lines.append("")
    print("\n".join(lines).strip())


if __name__ == "__main__":
    main()
