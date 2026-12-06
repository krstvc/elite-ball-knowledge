# Elite Ball Knowledge (ebk)

Elite ball knowledge: a football knowledge base for building football games and quizzes. Medallion layers in dbt on DuckDB:

- **bronze**: raw source snapshots, `data/bronze/<source>/<entity>/load_date=…/data.parquet` (never edited)
- **silver**: `stg_<source>__<entity>`, typed and deduped, newest snapshot only
- **gold**: the public, contract-enforced knowledge base that games build on (`gold.*` schema)

## Run

Quick start on the committed sample (~4k famous people, no network needed):

```bash
uv sync
mkdir -p data && cp -R fixtures/bronze data/
cd dbt && uv run dbt build --profiles-dir .
```

Then query `data/warehouse.duckdb`, schema `gold`. Set `EBK_DATA_DIR` to keep data somewhere other than `data/`.

Fresh data from Wikidata (paged through the public QLever endpoint, which allows 30s of query time per minute):

```bash
uv run python ingest/wikidata.py --min-sitelinks 40   # famous-people sample, ~3 min
uv run python ingest/wikidata.py                      # everyone, ~400k people
uv run python -m unittest discover -s ingest          # ingest tests
```

CI builds the committed sample on every push and PR, and the full live dataset weekly.

## Gold models

| Model | Grain | Powers |
|---|---|---|
| `dim_person` | person (Wikidata QID): players, managers, and their relatives | who-are-ya, search, difficulty via `fame_percentile` |
| `dim_team` | club / national / national_youth team | grids, filters (`is_reserve`, `is_women`) |
| `dim_nation` | country, incl. dissolved | nationality questions |
| `fct_career_spell` | person × team stint, in `career_order` | career path, grids |
| `fct_teammate_pair` | person × teammate × team, both directions | connections, "played with" |
| `fct_person_relation` | family edge, both directions | "sons of", "brothers who…" |
| `fct_person_fact` | long-tail trivia (nickname, birthplace, height, shirt number, other sport) | obscure trivia |

Match entities on IDs (QIDs), not names: e.g. Real Madrid is labelled "Real Madrid Club de Fútbol".

## Sources

| Source | License | Status |
|---|---|---|
| Wikidata via QLever | CC0 | in use |
| openfootball | CC0 | Phase 2 |
| engsoccerdata | GPL-2+ | needs a decision before use: publishing derived data may carry GPL obligations |

## License

MIT, see [LICENSE](LICENSE). Data from the sources keeps its own license (see Sources).
