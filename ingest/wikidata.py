"""Land Wikidata into bronze: one SPARQL query per entity -> raw all-varchar Parquet.

    uv run python ingest/wikidata.py                      # full universe
    uv run python ingest/wikidata.py --min-sitelinks 40   # small, famous-only sample (dev/CI)
    uv run python ingest/wikidata.py --only person team
    uv run python ingest/wikidata.py --max-age-days 5 --deadline-minutes 240   # CI: resume, stop in time

Output: $EBK_DATA_DIR/bronze/wikidata/<entity>/load_date=YYYY-MM-DD/data.parquet
"""

import argparse
import datetime as dt
import logging
import os
import pathlib
import re
import shutil
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

import duckdb

ENDPOINT = "https://qlever.dev/api/wikidata"  # QLever: no WDQS 60s timeout, handles full-universe queries
QUERIES = pathlib.Path(__file__).parent / "queries" / "wikidata"
PAGE = 200_000  # ~12s per page on QLever once the result is cached
# explicit RFC 4180 dialect: sniffing a page with no quoted values would split later descriptions on commas
CSV_OPTS = "all_varchar=true, header=true, strict_mode=true, delim=',', quote='\"', escape='\"'"
# tables that change slowly and cost a lot of QLever time: refresh less often than --max-age-days
REFRESH_DAYS = {"person_sitelink": 28}
DATA_DIR = pathlib.Path(os.environ.get("EBK_DATA_DIR", pathlib.Path(__file__).parents[1] / "data"))

PREFIXES = """
PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX p: <http://www.wikidata.org/prop/>
PREFIX ps: <http://www.wikidata.org/prop/statement/>
PREFIX psv: <http://www.wikidata.org/prop/statement/value/>
PREFIX psn: <http://www.wikidata.org/prop/statement/value-normalized/>
PREFIX pq: <http://www.wikidata.org/prop/qualifier/>
PREFIX pqv: <http://www.wikidata.org/prop/qualifier/value/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
PREFIX schema: <http://schema.org/>
PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
"""

log = logging.getLogger("ebk")


def setup_logging() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", datefmt="%Y-%m-%d %H:%M:%S")


class DeadlineReached(Exception):
    pass


def download(req: urllib.request.Request, path: pathlib.Path, attempts: int = 5, deadline: float | None = None) -> None:
    # Public endpoint: back off on rate limits (429) and transient server errors. With a deadline, rate limits
    # are retried until it: after a ~40 min budget wait QLever can answer 429 with a few seconds' Retry-After
    # several times in a row, which used up 5 attempts in CI.
    attempt = 0
    while True:
        try:
            with urllib.request.urlopen(req, timeout=1800) as resp, open(path, "wb") as f:
                shutil.copyfileobj(resp, f)
            return
        except urllib.error.HTTPError as e:
            retry_forever = e.code == 429 and deadline is not None
            if e.code not in (429, 500, 502, 503, 504) or (attempt >= attempts - 1 and not retry_forever):
                raise
            # honour Retry-After, but never below an exponential backoff (capped at 8 min)
            wait = max(int(e.headers.get("Retry-After") or 0), 15 * 2 ** min(attempt, 5))
            log.warning("HTTP %s (attempt %d), retrying in %ds", e.code, attempt + 1, wait)
            if deadline is not None and time.monotonic() + wait > deadline:
                raise DeadlineReached from e
            time.sleep(wait)
            attempt += 1


def snapshots(entity: str) -> list[pathlib.Path]:
    return sorted((DATA_DIR / "bronze" / "wikidata" / entity).glob("load_date=*/data.parquet"))


def last_load_date(entity: str) -> dt.date | None:
    snaps = snapshots(entity)
    return dt.date.fromisoformat(snaps[-1].parent.name.removeprefix("load_date=")) if snaps else None


def columns_changed(entity: str) -> bool:
    """True when the query now selects other columns than the last snapshot has, e.g. after a query edit."""
    query = (QUERIES / f"{entity}.rq").read_text()
    selected = set(re.findall(r"\?(\w+)", re.search(r"SELECT (?:DISTINCT )?(.+?) WHERE", query).group(1)))
    landed = {c[0] for c in duckdb.sql(f"describe select * from read_parquet('{snapshots(entity)[-1]}', hive_partitioning = false)").fetchall()}
    if selected != landed:
        log.info("%s: query columns changed since the last snapshot, refetching", entity)
    return selected != landed


def plan(entities: list[str], today: dt.date, max_age_days: int) -> list[str]:
    """Tables to fetch, oldest snapshot first, so a run that stops at its deadline leaves the freshest ones."""
    age = {e: last_load_date(e) for e in entities}
    limit = {e: max(max_age_days, REFRESH_DAYS.get(e, 0)) if max_age_days else 0 for e in entities}
    stale = [e for e in entities if age[e] is None or (today - age[e]).days >= limit[e] or columns_changed(e)]
    return sorted(stale, key=lambda e: age[e] or dt.date.min)


def fetch(entity: str, min_sitelinks: int, load_date: str, deadline: float | None = None) -> int:
    query = PREFIXES + (QUERIES / f"{entity}.rq").read_text().replace("$MIN_SITELINKS", str(min_sitelinks))
    # sort by every selected column so LIMIT/OFFSET pages tile one cached result exactly
    order_by = re.search(r"SELECT (?:DISTINCT )?(.+?) WHERE", query).group(1)
    out_dir = DATA_DIR / "bronze" / "wikidata" / entity / f"load_date={load_date}"
    con = duckdb.connect()
    previous = [p for p in snapshots(entity) if p.parent.name != f"load_date={load_date}"]
    previous_rows = con.sql(f"select count(*) from read_parquet('{previous[-1]}')").fetchall()[0][0] if previous else None
    with tempfile.TemporaryDirectory() as tmp:
        # Public QLever allows 30s of query time per 60s per IP and silently cuts streams that run longer.
        # So: page through the cached result, pause as long as each page took, and use offset = rows received
        # so far, so a page cut at a line break is re-requested from where it stopped. A mid-line cut fails
        # the strict parse below. A short page normally means the end, but a cut page is short too, so stop on
        # it only when the total is in line with the last snapshot; otherwise ask for the next (empty) page. A stream
        # cut before its first row is an empty page too, so an empty page ends the table only when asked twice.
        csvs, rows, t0, empty_pages = [], 0, time.monotonic(), 0
        while True:
            if deadline is not None and time.monotonic() > deadline:
                raise DeadlineReached
            req = urllib.request.Request(
                ENDPOINT,
                data=urllib.parse.urlencode({"query": f"{query}\nORDER BY {order_by}\nLIMIT {PAGE} OFFSET {rows}"}).encode(),
                headers={"Accept": "text/csv", "User-Agent": "elite-ball-knowledge-ingest/0.1"},
            )
            path = str(pathlib.Path(tmp) / f"{len(csvs)}.csv")
            started = time.monotonic()
            download(req, pathlib.Path(path), deadline=deadline)
            time.sleep(time.monotonic() - started)
            page_rows = con.sql(f"select count(*) from read_csv('{path}', {CSV_OPTS})").fetchall()[0][0]
            if page_rows == 0:
                empty_pages += 1
                if empty_pages == 2:
                    break
                continue
            empty_pages = 0
            csvs.append(path)
            rows += page_rows
            log.info("%s: page %d, %s rows, %.0fs", entity, len(csvs), f"{rows:,}", time.monotonic() - t0)
            # shortcut: a cut page that still leaves the total within 1% of last load goes unnoticed; tighten if
            # tables ever come up short
            if page_rows < PAGE and previous_rows is not None and rows >= 0.99 * previous_rows:
                break
        if rows == 0:
            raise RuntimeError(f"{entity}: query returned 0 rows, refusing to land an empty snapshot")
        out_dir.mkdir(parents=True, exist_ok=True)
        con.sql(f"copy (select * from read_csv({csvs}, {CSV_OPTS})) to '{out_dir / 'data.parquet'}' (format parquet)")
    return rows


def main() -> None:
    entities = sorted(q.stem for q in QUERIES.glob("*.rq"))
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-sitelinks", type=int, default=0)
    ap.add_argument("--only", nargs="*", choices=entities)
    ap.add_argument("--max-age-days", type=int, default=0, help="skip tables with a snapshot younger than this")
    ap.add_argument("--deadline-minutes", type=float, help="stop fetching after this; skipped tables keep their last snapshot")
    args = ap.parse_args()
    setup_logging()
    today = dt.date.today()
    deadline = time.monotonic() + args.deadline_minutes * 60 if args.deadline_minutes else None
    todo = plan(args.only or entities, today, args.max_age_days)
    log.info("fetching %d tables, oldest first: %s", len(todo), ", ".join(todo) or "none")
    failed = []
    for i, entity in enumerate(todo):
        log.info("%s: fetching", entity)
        try:
            rows = fetch(entity, args.min_sitelinks, today.isoformat(), deadline)
        except DeadlineReached:
            log.warning("deadline reached, left on their last snapshot: %s", ", ".join(todo[i:]))
            break
        except Exception:  # one bad table must not cost the others, or the week's build: it keeps its last snapshot
            log.exception("%s: failed, left on its last snapshot", entity)
            failed.append(entity)
            continue
        log.info("%s: done, %s rows", entity, f"{rows:,}")
    if failed:
        log.error("failed, left on their last snapshot: %s", ", ".join(failed))


if __name__ == "__main__":
    main()
