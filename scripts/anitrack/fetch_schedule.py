#!/usr/bin/env python3
"""Fetch weekly airing anime schedule from AniList's free keyless GraphQL API.
Caches results for 30 minutes to keep startup/refresh instant and polite.
"""

import json
import os
import sys
import time
import urllib.request

CACHE_PATH = os.path.expanduser("~/.cache/quickshell/anitrack_schedule.json")
CACHE_TTL = 1800

QUERY = """
query ($start: Int, $end: Int) {
  Page(page: 1, perPage: 45) {
    airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
      id
      airingAt
      episode
      media {
        id
        isAdult
        siteUrl
        popularity
        averageScore
        title {
          english
          romaji
        }
        coverImage {
          medium
        }
      }
    }
  }
}
"""


def fetch_schedule(force: bool = False):
    now = int(time.time())
    if not force and os.path.isfile(CACHE_PATH):
        try:
            age = now - int(os.path.getmtime(CACHE_PATH))
            if age < CACHE_TTL:
                with open(CACHE_PATH, "r", encoding="utf-8") as fh:
                    return json.load(fh)
        except Exception:
            pass

    start = now - 3600 * 6
    end = now + 86400 * 7
    payload = json.dumps({"query": QUERY, "variables": {"start": start, "end": end}}).encode("utf-8")
    req = urllib.request.Request(
        "https://graphql.anilist.co",
        data=payload,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "qscrow-anitrack/1.0",
        },
        method="POST",
    )

    with urllib.request.urlopen(req, timeout=12) as resp:
        data = json.loads(resp.read().decode("utf-8", errors="replace"))

    schedules = data.get("data", {}).get("Page", {}).get("airingSchedules", []) or []
    items = []
    for entry in schedules:
        media = entry.get("media") or {}
        if media.get("isAdult"):
            continue
        title_obj = media.get("title") or {}
        title = title_obj.get("english") or title_obj.get("romaji") or "Unknown"
        items.append(
            {
                "id": entry.get("id", 0),
                "title": title,
                "episode": entry.get("episode", 1),
                "airingAt": entry.get("airingAt", 0),
                "score": media.get("averageScore") or 0,
                "popularity": media.get("popularity") or 0,
                "cover": (media.get("coverImage") or {}).get("medium") or "",
                "url": media.get("siteUrl") or "https://anilist.co",
            }
        )

    out = {"fetchedAt": now, "items": items}
    try:
        os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
        with open(CACHE_PATH, "w", encoding="utf-8") as fh:
            json.dump(out, fh)
    except Exception:
        pass
    return out


def main():
    force = "--force" in sys.argv
    try:
        result = fetch_schedule(force=force)
        print(json.dumps(result))
    except Exception as exc:
        # Fallback to stale cache if offline
        if os.path.isfile(CACHE_PATH):
            try:
                with open(CACHE_PATH, "r", encoding="utf-8") as fh:
                    print(fh.read())
                return
            except Exception:
                pass
        print(json.dumps({"fetchedAt": 0, "items": [], "error": str(exc)}))


if __name__ == "__main__":
    main()
