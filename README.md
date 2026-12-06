# Elite Ball Knowledge (ebk)

Elite ball knowledge: a football knowledge base for building football games and quizzes. Medallion layers in dbt on DuckDB:

- **bronze**: raw source snapshots, `data/bronze/<source>/<entity>/load_date=…/data.parquet` (never edited)
- **silver**: `stg_<source>__<entity>`, typed and deduped, newest snapshot only
- **gold**: the public, contract-enforced knowledge base that games build on (`gold.*` schema)

## Run

Quick start on the committed sample (~4k famous people, every World Cup and Euro, two seasons of league football; no network needed):

```bash
uv sync
mkdir -p data && cp -R fixtures/bronze data/
cd dbt && uv run dbt build --profiles-dir .
```

Then query `data/warehouse.duckdb`, schema `gold`. Set `EBK_DATA_DIR` to keep data somewhere other than `data/`.

Fresh data from Wikidata (paged through the public QLever endpoint, which allows 30s of query time per minute):

```bash
uv run python ingest/wikidata.py --min-sitelinks 40   # famous-people sample, ~3 min
uv run python ingest/wikidata.py                      # everyone, ~400k people, ~15 min
uv run python ingest/openfootball.py                  # all openfootball matches, seconds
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
| `dim_competition` | competition (`en.1`, `worldcup`, `uefa.cl`…) | filters |
| `fct_match` | match: score after 90/120 min, half-time, penalties, `winner_side` | results quizzes, higher/lower |
| `fct_match_goal` | goal: minute, penalty, own goal, `scorer_id` | "who scored in the final" |
| `fct_match_lineup` | player in a match lineup (starter/bench, captain) | squad quizzes |
| `fct_standing` | final league table row, computed from results | "who finished 3rd" |
| `coverage` | competition × season: matches, goals, lineups and how many resolved to IDs | knowing what to trust |

Match entities on IDs (QIDs), not names: e.g. Real Madrid is labelled "Real Madrid Club de Fútbol".

Match data comes with names, which silver resolves to QIDs (`models/silver/resolve/`): teams by normalized
label or alias in 8 languages, scoped to the competition's countries, with a hand overrides seed for the rest;
players by name among the people with a career spell at that team that year. Unmatched names stay in the data
with a null ID and a `*_match_method` saying how (or whether) they matched. Check `coverage` before relying on
a competition: World Cup scorers resolve ~93%, recent league seasons 30-80% (Wikidata lags on current squads).

## Sources

| Source | License | Status |
|---|---|---|
| Wikidata via QLever | CC0 | in use |
| openfootball (football.json, worldcup.json, euro.json) | CC0 | in use: leagues and cups from 2010-11, World Cups 1930-2026, Euro 2020/2024 |
| engsoccerdata | GPL-2+ | not used: publishing derived data may carry GPL obligations |

## License

MIT, see [LICENSE](LICENSE). Data from the sources keeps its own license (see Sources).
