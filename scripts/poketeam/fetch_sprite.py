#!/usr/bin/env python3
"""On-demand Pokémon sprite fetcher for qscrow PokeTeamWidget.

Downloads ONLY the requested active Pokémon IDs (typically 6 sprites, ~15 KB total)
from PokeAPI's GitHub CDN into the local cache directory using atomic writes.
Prints a JSON object mapping str(id) -> absolute local file path.
"""

import json
import os
import sys
import urllib.error
import urllib.request

SPRITE_URLS = (
    "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/{id}.png",
    "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/other/official-artwork/{id}.png",
)


def fetch_one(cache_dir: str, poke_id: int) -> str:
    dest = os.path.join(cache_dir, f"{poke_id}.png")
    if os.path.isfile(dest) and os.path.getsize(dest) > 100:
        return dest

    os.makedirs(cache_dir, exist_ok=True)
    tmp_path = f"{dest}.tmp.{os.getpid()}"
    for template in SPRITE_URLS:
        url = template.format(id=poke_id)
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "qscrow/1.0"})
            with urllib.request.urlopen(req, timeout=10) as resp:
                data = resp.read()
            if len(data) < 100:
                continue
            with open(tmp_path, "wb") as f:
                f.write(data)
            os.replace(tmp_path, dest)
            return dest
        except (urllib.error.URLError, OSError, TimeoutError):
            if os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass
    return ""


def main() -> int:
    if len(sys.argv) < 3:
        print("{}")
        return 0
    cache_dir = sys.argv[1]
    result: dict[str, str] = {}
    seen: set[int] = set()
    for raw in sys.argv[2:]:
        try:
            pid = int(raw)
        except ValueError:
            continue
        if pid <= 0 or pid > 1025 or pid in seen:
            continue
        seen.add(pid)
        path = fetch_one(cache_dir, pid)
        if path:
            result[str(pid)] = path
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
