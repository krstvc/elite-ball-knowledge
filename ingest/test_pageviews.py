import datetime as dt
import io
import pathlib
import tempfile
import unittest
import urllib.error
from unittest import mock

import pageviews


class CountViews(unittest.TestCase):
    def test_sums_access_methods_of_our_articles_only(self):
        lines = [
            b"en.wikipedia Lionel_Messi 70057 desktop 100 A50B50\n",
            b"en.wikipedia Lionel_Messi 70057 mobile-web 250 A250\n",
            b"en.wikipedia Lionel_Messi null mobile-app 7 A7\n",  # no page id: still 6 fields
            b"es.wikipedia Lionel_Messi desktop 30 A30\n",  # 5-field row (no page id column)
            b"en.wikipedia Lionel_Richie 1 desktop 999 A999\n",
            b"en.wiktionary Lionel_Messi 1 desktop 5 A5\n",
            b"en.wikipedia\n",
        ]
        keys = {b"en.wikipedia Lionel_Messi", b"es.wikipedia Lionel_Messi"}
        self.assertEqual(
            dict(pageviews.count_views(lines, keys)),
            {b"en.wikipedia Lionel_Messi": 357, b"es.wikipedia Lionel_Messi": 30},
        )


class FakeResponse(io.BytesIO):
    def __init__(self, data, status, size):
        super().__init__(data)
        self.status, self.headers = status, {"Content-Length": str(size)}


class Resume(unittest.TestCase):
    def test_a_dropped_download_resumes_where_it_stopped(self):
        data = bytes(range(256)) * 40
        requests = []

        def urlopen(req, timeout):
            requests.append(req.headers.get("Range"))
            start = int(req.headers["Range"].split("=")[1].rstrip("-")) if "Range" in req.headers else 0
            # every connection drops after 3000 bytes
            return FakeResponse(data[start:start + 3000], 206 if start else 200, len(data) - start)

        with mock.patch.object(pageviews.urllib.request, "urlopen", urlopen), mock.patch.object(pageviews.time, "sleep"):
            got = io.BufferedReader(pageviews.ResumingReader("http://x")).read()
        self.assertEqual(got, data)
        self.assertEqual(requests, [None, "bytes=3000-", "bytes=6000-", "bytes=9000-"])


class Published(unittest.TestCase):
    def head(self, code):
        def urlopen(req, timeout):
            if code != 200:
                raise urllib.error.HTTPError(req.full_url, code, "error", {}, None)
        return mock.patch.object(pageviews.urllib.request, "urlopen", urlopen)

    def test_a_server_error_skips_the_month_instead_of_failing_the_build(self):
        for code, expected in [(200, True), (404, False), (503, False)]:
            with self.head(code):
                self.assertIs(pageviews.published("2026-10"), expected)


class Window(unittest.TestCase):
    def test_completed_months_cross_the_year(self):
        self.assertEqual(pageviews.completed_months(dt.date(2027, 2, 14), 3), ["2027-01", "2026-12", "2026-11"])

    def test_prune_keeps_the_newest_months(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(pageviews, "OUT", pathlib.Path(tmp)):
            for m in ["2025-10", "2025-11", "2025-12", "2026-01"]:
                (pathlib.Path(tmp) / f"month={m}").mkdir()
            pageviews.prune(2)
            self.assertEqual(sorted(p.name for p in pathlib.Path(tmp).iterdir()), ["month=2025-12", "month=2026-01"])


if __name__ == "__main__":
    unittest.main()
