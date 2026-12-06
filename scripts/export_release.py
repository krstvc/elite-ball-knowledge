"""Package the gold layer for consumers: what gets uploaded to R2.

    uv run python scripts/export_release.py release/

Writes into the output folder:
    ebk.duckdb            gold tables only, schema "gold" (attach it read-only, even over HTTPS)
    gold/<table>.parquet  the same tables as Parquet, for tools that are not DuckDB
    manifest.json         dbt manifest (model docs, contracts, lineage), copied from dbt/target
    docs/index.html       static dbt docs site, if `dbt docs generate --static` has run
"""

import pathlib
import shutil
import sys

import duckdb

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "ingest"))
from wikidata import DATA_DIR, log, setup_logging  # noqa: E402

TARGET = ROOT / "dbt" / "target"


def export(warehouse: pathlib.Path, out: pathlib.Path) -> dict[str, int]:
    out.mkdir(parents=True, exist_ok=True)
    (out / "gold").mkdir(exist_ok=True)
    db = out / "ebk.duckdb"
    db.unlink(missing_ok=True)
    con = duckdb.connect()
    con.sql(f"attach '{warehouse}' as src (read_only true)")
    con.sql(f"attach '{db}' as ebk")
    con.sql("create schema ebk.gold")
    tables = [r[0] for r in con.sql(
        "select table_name from duckdb_tables() where database_name = 'src' and schema_name = 'gold' order by 1"
    ).fetchall()]
    if not tables:
        raise RuntimeError(f"{warehouse}: no gold tables, run dbt build first")
    counts = {}
    for t in tables:
        con.sql(f"create table ebk.gold.{t} as select * from src.gold.{t}")
        con.sql(f"copy src.gold.{t} to '{out / 'gold' / t}.parquet' (format parquet, compression zstd)")
        counts[t] = con.sql(f"select count(*) from ebk.gold.{t}").fetchall()[0][0]
        written = con.sql(f"select count(*) from read_parquet('{out / 'gold' / t}.parquet')").fetchall()[0][0]
        assert counts[t] == written == con.sql(f"select count(*) from src.gold.{t}").fetchall()[0][0], t
    con.close()
    return counts


def main() -> None:
    setup_logging()
    out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "release")
    counts = export(DATA_DIR / "warehouse.duckdb", out)
    shutil.copy(TARGET / "manifest.json", out / "manifest.json")
    if (TARGET / "static_index.html").exists():
        (out / "docs").mkdir(exist_ok=True)
        shutil.copy(TARGET / "static_index.html", out / "docs" / "index.html")
    for t, n in counts.items():
        log.info("%s: %s rows", t, f"{n:,}")


if __name__ == "__main__":
    main()
