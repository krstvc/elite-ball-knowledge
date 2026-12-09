import datetime as dt
import io
import pathlib
import tempfile
import unittest
import urllib.error
import urllib.request
from unittest import mock

import duckdb

import wikidata
from wikidata import CSV_OPTS


class CsvDialect(unittest.TestCase):
    def test_comma_in_later_page_does_not_shift_columns(self):
        # Real CI failure: DuckDB sniffs "no quoting" from an unquoted first page, then splits
        # "Bojan Krkić, Sr." on a later page; the empty trailing column hides it from strict_mode.
        header = "person,label,label_mul,gender,sitelinks,kinship\n"
        with tempfile.TemporaryDirectory() as tmp:
            first = pathlib.Path(tmp, "0.csv")
            second = pathlib.Path(tmp, "1.csv")
            first.write_text(header + "".join(f"Q{i},Name {i},,http://x/Q6581097,{i},\n" for i in range(10)))
            second.write_text(header + 'Qx,"Bojan Krkić, Sr.",,http://x/Q6581097,3,\n')
            row = duckdb.connect().sql(
                f"select label, gender, sitelinks from read_csv({[str(first), str(second)]}, {CSV_OPTS}) "
                "where person = 'Qx'"
            ).fetchall()
        self.assertEqual(row, [("Bojan Krkić, Sr.", "http://x/Q6581097", "3")])


class Resume(unittest.TestCase):
    """fetch / plan against a fake endpoint that serves `total` rows in pages of 2."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.data = pathlib.Path(tmp.name)
        for target, value in [("DATA_DIR", self.data), ("PAGE", 2), ("QUERIES", self.data / "q")]:
            patcher = mock.patch.object(wikidata, target, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        (self.data / "q").mkdir()
        (self.data / "q" / "t.rq").write_text("SELECT ?a WHERE { ?a ?b ?c }")
        self.calls = 0

    def serve(self, total, cut_at_call=None):
        def download(req, path, deadline=None):
            self.calls += 1
            offset = int(req.data.decode().rsplit("OFFSET+", 1)[1])
            end = offset if self.calls == cut_at_call else min(offset + 2, total)  # a stream cut before its first row
            path.write_text("a\n" + "".join(f"Q{i}\n" for i in range(offset, end)))
        return mock.patch.object(wikidata, "download", download)

    def snapshot(self, day, rows):
        out = self.data / "bronze" / "wikidata" / "t" / f"load_date={day}"
        out.mkdir(parents=True)
        duckdb.sql(f"copy (select 'Q' || range as a from range({rows})) to '{out / 'data.parquet'}' (format parquet)")

    def test_without_a_previous_snapshot_a_short_page_is_confirmed_by_two_empty_ones(self):
        with self.serve(5):
            self.assertEqual(wikidata.fetch("t", 0, "2026-12-07"), 5)
        self.assertEqual(self.calls, 5)  # 2 + 2 + 1 + empty + empty

    def test_a_page_cut_before_its_first_row_does_not_end_the_table(self):
        self.snapshot("2026-11-30", 5)
        with self.serve(5, cut_at_call=2):
            self.assertEqual(wikidata.fetch("t", 0, "2026-12-07"), 5)  # not 2: the cut is asked again
        self.assertEqual(self.calls, 4)  # 2 + cut + 2 + 1

    def test_short_page_in_line_with_last_snapshot_ends_the_table(self):
        self.snapshot("2026-11-30", 5)
        with self.serve(5):
            self.assertEqual(wikidata.fetch("t", 0, "2026-12-07"), 5)
        self.assertEqual(self.calls, 3)

    def test_short_page_well_below_last_snapshot_keeps_paging(self):
        self.snapshot("2026-11-30", 50)
        with self.serve(5):
            self.assertEqual(wikidata.fetch("t", 0, "2026-12-07"), 5)
        self.assertEqual(self.calls, 5)

    def test_a_failing_table_does_not_stop_the_others(self):
        for name in ("broken", "fine"):
            (self.data / "q" / f"{name}.rq").write_text("SELECT ?a WHERE { ?a ?b ?c }")
        fetched = []

        def fetch(entity, *args):
            if entity == "broken":
                raise RuntimeError("cut mid-line")
            fetched.append(entity)
            return 1

        with mock.patch.object(wikidata, "fetch", fetch), mock.patch("sys.argv", ["wikidata.py", "--only", "broken", "fine"]):
            wikidata.main()
        self.assertEqual(fetched, ["fine"])

    def test_past_deadline_raises_before_requesting(self):
        with self.serve(5), self.assertRaises(wikidata.DeadlineReached):
            wikidata.fetch("t", 0, "2026-12-07", deadline=0)
        self.assertEqual(self.calls, 0)

    def landed(self, name, day, columns="a"):
        (self.data / "q" / f"{name}.rq").write_text("SELECT DISTINCT ?a ?b WHERE { ?a ?p ?b }")
        out = self.data / "bronze" / "wikidata" / name / f"load_date={day}"
        out.mkdir(parents=True)
        duckdb.sql(f"copy (select {columns} from (select 1 as a, 2 as b, 3 as c)) to '{out / 'data.parquet'}' (format parquet)")

    def test_plan_skips_fresh_tables_and_fetches_oldest_first(self):
        for name, day in [("fresh", "2026-12-05"), ("old", "2026-11-23"), ("older", "2026-11-16")]:
            self.landed(name, day, columns="b, a")
        plan = wikidata.plan(["fresh", "missing", "old", "older"], dt.date(2026, 12, 7), max_age_days=5)
        self.assertEqual(plan, ["missing", "older", "old"])
        self.assertEqual(len(wikidata.plan(["fresh", "old"], dt.date(2026, 12, 7), max_age_days=0)), 2)

    def test_slow_tables_refresh_less_often_unless_everything_is_refetched(self):
        self.landed("person_sitelink", "2026-11-23", columns="b, a")
        self.assertEqual(wikidata.plan(["person_sitelink"], dt.date(2026, 12, 7), max_age_days=5), [])
        self.assertEqual(wikidata.plan(["person_sitelink"], dt.date(2026, 12, 21), max_age_days=5), ["person_sitelink"])
        self.assertEqual(wikidata.plan(["person_sitelink"], dt.date(2026, 12, 7), max_age_days=0), ["person_sitelink"])

    def test_plan_refetches_a_fresh_table_whose_query_columns_changed(self):
        self.landed("added", "2026-12-06", columns="a")
        self.landed("removed", "2026-12-06", columns="a, b, c")
        self.assertEqual(wikidata.plan(["added", "removed"], dt.date(2026, 12, 7), max_age_days=5), ["added", "removed"])


class Retry(unittest.TestCase):
    def rate_limited(self, times):
        calls = []

        def urlopen(req, timeout):
            calls.append(req)
            if len(calls) <= times:
                raise urllib.error.HTTPError(req.full_url, 429, "Too Many Requests", {"Retry-After": "2"}, None)
            return io.BytesIO(b"a\nQ1\n")

        return calls, mock.patch.object(wikidata.urllib.request, "urlopen", urlopen)

    def test_rate_limits_are_retried_until_the_deadline(self):
        calls, patch = self.rate_limited(8)
        with tempfile.TemporaryDirectory() as tmp, patch, mock.patch.object(wikidata.time, "sleep"):
            wikidata.download(urllib.request.Request("http://x"), pathlib.Path(tmp, "p.csv"), deadline=float("inf"))
        self.assertEqual(len(calls), 9)

    def test_without_a_deadline_rate_limits_give_up_after_the_attempts(self):
        calls, patch = self.rate_limited(8)
        with tempfile.TemporaryDirectory() as tmp, patch, mock.patch.object(wikidata.time, "sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                wikidata.download(urllib.request.Request("http://x"), pathlib.Path(tmp, "p.csv"))
        self.assertEqual(len(calls), 5)


if __name__ == "__main__":
    unittest.main()
