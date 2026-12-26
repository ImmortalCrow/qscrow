import contextlib
import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/wallpapers/moewalls-search.py"


def load_parser():
    if not SCRIPT.exists():
        return None
    spec = importlib.util.spec_from_file_location("moewalls_search", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class MoeWallsSearchTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parser = load_parser()

    def parser_call(self, name, *args):
        self.assertIsNotNone(self.parser, "scripts/wallpapers/moewalls-search.py is missing")
        return getattr(self.parser, name)(*args)

    def test_build_url_encodes_name_and_tag(self):
        build_url = lambda q, p: self.parser_call("build_url", q, p)
        self.assertEqual(build_url("cyberpunk city", 2), "https://moewalls.com/page/2/?s=cyberpunk%20city")
        self.assertEqual(build_url("#anime", 1), "https://moewalls.com/tag/anime/")

    def test_build_url_defaults_to_anime_category(self):
        self.assertEqual(self.parser_call("build_url", "", 1), "https://moewalls.com/category/anime/")

    def test_parse_cards_extracts_title_thumb_and_preview(self):
        html = ('<a href="https://moewalls.com/anime/sample-live-wallpaper/">'
                '<img src="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb-364x205.jpg" '
                'srcset="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb.jpg 1920w"></a>')
        cards = self.parser_call("parse_cards", html)
        self.assertEqual(len(cards), 1)
        self.assertEqual(cards[0]["title"], "sample")
        self.assertEqual(cards[0]["url"], "https://moewalls.com/anime/sample-live-wallpaper/")
        self.assertEqual(cards[0]["video"], "https://moewalls.com/wp-content/uploads/preview/2026/sample-preview.webm")

    def test_no_cards_produces_empty_results(self):
        self.assertEqual(self.parser_call("parse_cards", "<html><body>No wallpapers found</body></html>"), [])

    def test_parse_last_page_reads_the_pager_not_a_total_count(self):
        html = ('<div class="pagination loop-pagination">'
                '<span aria-current="page" class="page-numbers current">1</span>'
                '<a class="page-numbers" href="https://moewalls.com/category/anime/page/2/">2</a>'
                '<a class="page-numbers" href="https://moewalls.com/category/anime/page/3/">3</a>'
                '<span class="page-numbers dots">&hellip;</span>'
                '<a class="page-numbers" href="https://moewalls.com/category/anime/page/319/">319</a>'
                '</div>')
        self.assertEqual(self.parser_call("parse_last_page", html), 319)

    def test_parse_last_page_without_a_pager_is_one(self):
        self.assertEqual(self.parser_call("parse_last_page", "<html><body>No pager</body></html>"), 1)

    def test_main_emits_the_last_page_before_the_cards(self):
        html = ('<div class="pagination loop-pagination">'
                '<span class="page-numbers current">1</span>'
                '<a class="page-numbers" href="https://moewalls.com/?s=x&paged=2">2</a>'
                '<a class="page-numbers" href="https://moewalls.com/page/27/?s=x">27</a>'
                '</div>'
                '<a href="https://moewalls.com/anime/sample-live-wallpaper/">'
                '<img src="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb-364x205.jpg">'
                '</a>')
        out = io.StringIO()
        with patch.object(self.parser, "fetch_text", return_value=html):
            with contextlib.redirect_stdout(out):
                code = self.parser.main(["moewalls-search.py", "x", "1"])
        self.assertEqual(code, 0)
        lines = [json.loads(line) for line in out.getvalue().splitlines() if line.strip()]
        self.assertEqual(lines[0], {"meta": {"page": 1, "lastPage": 27}})
        self.assertEqual(lines[1]["url"], "https://moewalls.com/anime/sample-live-wallpaper/")

    def test_preview_url_falls_back_to_detail(self):
        detail = ('<video><source src="/wp-content/uploads/preview/2026/other-preview.webm" '
                  'type="video/mp4" /></video>'
                  '<a href="https://www.pixiv.net/artworks/123">Source</a>')
        self.assertEqual(self.parser_call("parse_detail", detail), {
            "video": "https://moewalls.com/wp-content/uploads/preview/2026/other-preview.webm",
            "source": "https://www.pixiv.net/artworks/123",
            "download": "",
        })

    def test_parse_detail_extracts_the_original_quality_download_url(self):
        detail = ('<div class="widget">'
                  '<a id="moe-download" data-id="21908" '
                  'data-url="3sHvFicf%2BKnwkDl20QTZG4ljtVxE7d5lCQFmpv0ldIT4HTPJwPvHMYOvvfUU6ao0cZj3bJ%2F2xIfp%2FZNJ" '
                  'rel="nofollow" class="g1-button" href="#">Download Wallpaper</a>'
                  '</div>')
        parsed = self.parser_call("parse_detail", detail)
        self.assertEqual(
            parsed["download"],
            "https://go.moewalls.com/download.php?video="
            "3sHvFicf%2BKnwkDl20QTZG4ljtVxE7d5lCQFmpv0ldIT4HTPJwPvHMYOvvfUU6ao0cZj3bJ%2F2xIfp%2FZNJ",
        )

    def test_detail_mode_prints_one_resolved_card(self):
        html = ('<video><source src="/wp-content/uploads/preview/2026/detail-preview.webm" '
                'type="video/webm" /></video>')
        out = io.StringIO()
        with patch.object(self.parser, "fetch_text", return_value=html):
            with contextlib.redirect_stdout(out):
                code = self.parser.main([
                    "moewalls-search.py",
                    "--detail",
                    "https://moewalls.com/anime/detail-live-wallpaper/",
                ])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out.getvalue()), {
            "video": "https://moewalls.com/wp-content/uploads/preview/2026/detail-preview.webm",
            "source": "",
            "download": "",
        })


if __name__ == "__main__":
    unittest.main()
