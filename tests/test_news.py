"""Unit tests for scripts/news/news.py (offline, no network access)."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]
NEWS_SCRIPT = REPO_ROOT / "scripts" / "news" / "news.py"


def _load_news_module():
    spec = importlib.util.spec_from_file_location("qscrow_news_under_test", NEWS_SCRIPT)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class NewsHelpersTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.news = _load_news_module()

    def test_normalize_ticker(self) -> None:
        self.assertEqual(self.news.normalize_ticker(" nvda "), "NVDA")
        self.assertEqual(self.news.normalize_ticker("brk.b"), "BRK.B")
        self.assertEqual(self.news.normalize_ticker("^GSPC"), "^GSPC")
        self.assertEqual(self.news.normalize_ticker("BTC-USD"), "BTC-USD")
        self.assertEqual(self.news.normalize_ticker(""), "")
        self.assertEqual(self.news.normalize_ticker("$(whoami)"), "")
        self.assertEqual(self.news.normalize_ticker("A" * 25), "")

    def test_parse_tickers_list_caps_at_three_and_dedupes(self) -> None:
        self.assertEqual(
            self.news.parse_tickers_list("nvda, aapl; NVDA tsla msft", "AMD"),
            ["NVDA", "AAPL", "TSLA"],
        )
        self.assertEqual(self.news.parse_tickers_list("", "amd"), ["AMD"])
        self.assertEqual(self.news.parse_tickers_list("!!!", ""), ["NVDA"])

    def test_normalize_category_aliases_and_fallback(self) -> None:
        self.assertEqual(self.news.normalize_category("technology"), "tech")
        self.assertEqual(self.news.normalize_category("TICKERS"), "stocks")
        self.assertEqual(self.news.normalize_category("top"), "all")
        self.assertEqual(self.news.normalize_category("markets"), "markets")
        self.assertEqual(self.news.normalize_category("invalid_cat"), "business")

    def test_strip_html_and_timestamp_parsing(self) -> None:
        self.assertEqual(self.news.strip_html("<b>AI &amp; Chips</b>   <i>2026</i>"), "AI & Chips 2026")
        self.assertEqual(self.news.parse_timestamp_ms(1_700_000_000), 1_700_000_000_000)
        self.assertEqual(self.news.parse_timestamp_ms(1_700_000_000_123), 1_700_000_000_123)
        self.assertGreater(self.news.parse_timestamp_ms("2026-05-01T12:00:00Z"), 0)
        self.assertGreater(self.news.parse_timestamp_ms("Fri, 01 May 2026 12:00:00 GMT"), 0)
        self.assertEqual(self.news.parse_timestamp_ms("not-a-date"), 0)

    def test_make_article_extracts_google_rss_publisher_and_truncates_summary(self) -> None:
        art = self.news.make_article(
            title="Chipmakers rally on earnings - Reuters",
            url="https://example.com/news/1",
            summary="x" * 250,
            category="markets",
        )
        assert art is not None
        self.assertEqual(art["title"], "Chipmakers rally on earnings")
        self.assertEqual(art["source"], "Reuters")
        self.assertTrue(art["summary"].endswith("..."))
        self.assertLessEqual(len(art["summary"]), 220)
        self.assertIsNone(self.news.make_article("", "https://example.com"))
        self.assertIsNone(self.news.make_article("Headline", ""))

    def test_dedupe_and_sort(self) -> None:
        items = [
            self.news.make_article("Older story", "https://example.com/a?utm=1", published_ms=1000),
            self.news.make_article("Duplicate URL", "https://example.com/a?utm=2", published_ms=2000),
            self.news.make_article("Newer story", "https://example.com/b", published_ms=5000),
            self.news.make_article("Newer story!", "https://other.example/c", published_ms=4000),
        ]
        result = self.news.dedupe_and_sort(items, limit=10)
        self.assertEqual([item["title"] for item in result], ["Newer story", "Older story"])

    def test_rate_limit_roundtrip_in_temp_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            rate_file = str(Path(tmp) / "rate_limits.json")
            with (
                mock.patch.object(self.news, "CACHE_DIR", tmp),
                mock.patch.object(self.news, "RATE_LIMIT_FILE", rate_file),
            ):
                self.assertEqual(self.news.get_rate_limit_remaining("finnhub"), 0)
                backoff = self.news.record_rate_limit("finnhub", retry_after_sec=120)
                self.assertEqual(backoff, 120)
                self.assertGreater(self.news.get_rate_limit_remaining("finnhub"), 0)
                self.news.clear_rate_limit("finnhub")
                self.assertEqual(self.news.get_rate_limit_remaining("finnhub"), 0)


if __name__ == "__main__":
    unittest.main()
