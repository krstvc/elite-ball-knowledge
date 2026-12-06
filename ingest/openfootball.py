"""Land openfootball match data into bronze: one row per match, the match kept as raw JSON.

    uv run python ingest/openfootball.py

Reads the repos' GitHub tarballs in memory (nothing is extracted to disk) and keeps every JSON file
that has a "matches" list. Silver decides which file wins when both plain and -full versions exist.

Output: $EBK_DATA_DIR/bronze/openfootball/match/load_date=YYYY-MM-DD/data.parquet
"""

import datetime as dt
import io
import json
import pathlib
import tarfile
import tempfile
import urllib.request

import duckdb

from wikidata import DATA_DIR, download, log, setup_logging

REPOS = ["football.json", "worldcup.json", "euro.json"]  # all CC0


def rows_from_tarball(repo: str, data: bytes) -> list[dict]:
    rows = []
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as tar:
        for member in tar:
            if not (member.isfile() and member.name.endswith(".json")):
                continue
            doc = json.load(tar.extractfile(member))
            if not isinstance(doc, dict) or not isinstance(doc.get("matches"), list):
                continue  # groups, squads, stadiums, teams... not match files
            path = member.name.split("/", 1)[1]  # drop the "<repo>-master/" prefix
            for i, match in enumerate(doc["matches"]):
                rows.append({
                    "repo": repo,
                    "path": path,
                    "competition_name": doc.get("name"),
                    "match_index": i,
                    "match_json": json.dumps(match, ensure_ascii=False),
                })
    return rows


def main() -> None:
    setup_logging()
    rows = []
    with tempfile.TemporaryDirectory() as tmp:
        for repo in REPOS:
            tgz = pathlib.Path(tmp, f"{repo}.tgz")
            download(urllib.request.Request(f"https://codeload.github.com/openfootball/{repo}/tar.gz/refs/heads/master"), tgz)
            repo_rows = rows_from_tarball(repo, tgz.read_bytes())
            if not repo_rows:
                raise RuntimeError(f"{repo}: no match files found, refusing to land an empty snapshot")
            log.info("%s: %s matches", repo, f"{len(repo_rows):,}")
            rows += repo_rows
        ndjson = pathlib.Path(tmp, "matches.ndjson")
        ndjson.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
        out_dir = DATA_DIR / "bronze" / "openfootball" / "match" / f"load_date={dt.date.today().isoformat()}"
        out_dir.mkdir(parents=True, exist_ok=True)
        columns = "{repo: 'VARCHAR', path: 'VARCHAR', competition_name: 'VARCHAR', match_index: 'INTEGER', match_json: 'VARCHAR'}"
        duckdb.connect().sql(
            f"copy (select * from read_json('{ndjson}', format = 'newline_delimited', columns = {columns})) "
            f"to '{out_dir / 'data.parquet'}' (format parquet)"
        )


if __name__ == "__main__":
    main()
