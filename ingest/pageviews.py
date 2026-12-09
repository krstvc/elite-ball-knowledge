"""Land Wikimedia page views of our people's Wikipedia articles into bronze: one partition per month.

    uv run python ingest/pageviews.py                        # fetch the missing months of the last 12
    uv run python ingest/pageviews.py --months 1             # only the newest month
    uv run python ingest/pageviews.py --deadline-minutes 40  # CI: start no month after 40 minutes

Streams Wikimedia's monthly "pageview complete" dump (CC0; ~3.9 GB bz2, ~370M lines, 15-30 min)
and keeps only the articles in the newest wikidata person_sitelink snapshot, so run wikidata.py first. Months
that drop out of the window are deleted, so bronze (and its copy on R2) holds the last 12.

Output: $EBK_DATA_DIR/bronze/wikimedia/pageviews/month=YYYY-MM/data.parquet (wiki, title, views)
"""

import argparse
import bz2
import collections
import csv
import datetime as dt
import http.client
import io
import shutil
import tempfile
import time
import urllib.request
from collections.abc import Iterable

import duckdb

from wikidata import DATA_DIR, log, setup_logging, snapshots

DUMPS = "https://dumps.wikimedia.org/other/pageview_complete/monthly"
OUT = DATA_DIR / "bronze" / "wikimedia" / "pageviews"
HEADERS = {"User-Agent": "elite-ball-knowledge-ingest/0.1"}


def dump_url(month: str) -> str:
    return f"{DUMPS}/{month[:4]}/{month}/pageviews-{month.replace('-', '')}-user.bz2"


def completed_months(today: dt.date, n: int) -> list[str]:
    """The n calendar months before today's, newest first."""
    months, first = [], today.replace(day=1)
    for _ in range(n):
        first = (first - dt.timedelta(days=1)).replace(day=1)
        months.append(first.strftime("%Y-%m"))
    return months


def published(month: str) -> bool:
    try:
        urllib.request.urlopen(urllib.request.Request(dump_url(month), method="HEAD", headers=HEADERS), timeout=60)
        return True
    except (OSError, http.client.HTTPException) as e:  # HTTPError and URLError are OSErrors
        if getattr(e, "code", None) != 404:  # 404: not out yet; anything else must not fail the build
            log.warning("%s: could not check for the dump (%s), skipping it this run", month, e)
        return False


class ResumingReader(io.RawIOBase):
    """Reads a URL to its Content-Length, reconnecting with a Range request when the connection drops: a 30-minute
    download from dumps.wikimedia.org was cut short without an error."""

    def __init__(self, url: str, reconnects: int = 20):
        self.url, self.pos, self.reconnects = url, 0, reconnects
        self.resp = self._open()
        self.size = int(self.resp.headers["Content-Length"])

    def _open(self):
        headers = dict(HEADERS, **({"Range": f"bytes={self.pos}-"} if self.pos else {}))
        resp = urllib.request.urlopen(urllib.request.Request(self.url, headers=headers), timeout=600)
        if self.pos and resp.status != 206:
            raise OSError(f"{self.url}: server ignored the Range request")
        return resp

    def readable(self) -> bool:
        return True

    def readinto(self, buf) -> int:
        while True:
            try:
                n = self.resp.readinto(buf)
            except (OSError, http.client.HTTPException) as e:
                n, error = 0, e
            else:
                error = "connection closed early"
            if n or self.pos >= self.size:
                self.pos += n
                return n
            if self.reconnects == 0:
                raise OSError(f"{self.url}: gave up at byte {self.pos:,} of {self.size:,}")
            self.reconnects -= 1
            log.warning("download dropped at %.0f%% (%s), resuming", 100 * self.pos / self.size, error)
            self.resp.close()
            time.sleep(10)
            self.resp = self._open()

    def close(self) -> None:
        self.resp.close()
        super().close()


def article_keys() -> set[bytes]:
    """'en.wikipedia Lionel_Messi' for every article in the newest person_sitelink snapshot, as the dump writes it."""
    snapshot = snapshots("person_sitelink")[-1]
    rows = duckdb.sql(
        "select distinct replace(replace(wiki, 'https://', ''), '.org/', '') || ' ' || replace(title, ' ', '_') "
        f"from read_parquet('{snapshot}', hive_partitioning = false)"
    ).fetchall()
    return {r[0].encode() for r in rows}


def count_views(lines: Iterable[bytes], keys: set[bytes]) -> dict[bytes, int]:
    """Monthly views per article, summed over access methods. Lines are 'wiki title [page_id] access views daily'."""
    views = collections.defaultdict(int)
    for line in lines:
        parts = line.split(b" ", 2)
        if len(parts) == 3 and (key := parts[0] + b" " + parts[1]) in keys:
            views[key] += int(parts[2].split(b" ")[-2])
    return views


def fetch(month: str, keys: set[bytes]) -> int:
    started = time.monotonic()
    with bz2.open(io.BufferedReader(ResumingReader(dump_url(month)), 1 << 20)) as lines:
        views = count_views(lines, keys)
    if not views:
        raise RuntimeError(f"{month}: no views for any of our articles, refusing to land an empty month")
    out_dir = OUT / f"month={month}"
    with tempfile.TemporaryDirectory() as tmp:
        path = f"{tmp}/views.csv"
        with open(path, "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            for key, n in views.items():
                wiki, title = key.decode("utf-8", "replace").split(" ", 1)
                w.writerow([wiki, title, n])
        staged = f"{tmp}/data.parquet"
        duckdb.sql(
            f"copy (select * from read_csv('{path}', header = false, quote = '\"', escape = '\"', "
            "columns = {wiki: 'VARCHAR', title: 'VARCHAR', views: 'BIGINT'})) "
            f"to '{staged}' (format parquet)"
        )
        out_dir.mkdir(parents=True, exist_ok=True)
        shutil.move(staged, out_dir / "data.parquet")
    log.info("%s: %s articles with views, %.0f min", month, f"{len(views):,}", (time.monotonic() - started) / 60)
    return len(views)


def prune(keep: int) -> None:
    """Keep the newest `keep` months on disk."""
    for old in sorted(OUT.glob("month=*"))[:-keep]:
        shutil.rmtree(old)
        log.info("%s: out of the window, deleted", old.name)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--months", type=int, default=12, help="window of months to keep")
    ap.add_argument("--deadline-minutes", type=float, help="start no new month after this")
    args = ap.parse_args()
    setup_logging()
    deadline = time.monotonic() + args.deadline_minutes * 60 if args.deadline_minutes else None
    # a month's dump appears about three weeks after it ends, so look two months further back
    window = [m for m in completed_months(dt.date.today(), args.months + 2) if published(m)][: args.months]
    if not window:
        log.warning("page views: no published month found, skipping")
        return
    have = {p.name.removeprefix("month=") for p in OUT.glob("month=*")}
    todo = [m for m in window if m not in have]
    log.info("page views: window %s to %s, fetching %d months: %s", window[-1], window[0], len(todo), ", ".join(todo) or "none")
    if todo and not snapshots("person_sitelink"):
        log.warning("no wikidata person_sitelink snapshot yet, run ingest/wikidata.py first; skipping page views")
        return
    keys = article_keys() if todo else set()
    for i, month in enumerate(todo):
        if deadline is not None and time.monotonic() > deadline:
            log.warning("deadline reached, left for the next run: %s", ", ".join(todo[i:]))
            break
        log.info("%s: fetching %s", month, dump_url(month))
        try:
            fetch(month, keys)
        except (OSError, EOFError, http.client.HTTPException) as e:  # keep what we have, retry next run
            log.warning("%s: failed (%s), left for the next run", month, e)
    prune(args.months)


if __name__ == "__main__":
    main()
