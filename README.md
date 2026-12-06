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
| `fct_coach_spell` | person × team coaching stint (head coach, caretaker, assistant…) | "managed by", manager career path |
| `fct_honour` | competition season × winner (league titles, cups) | "who won the 1999 Champions League" |
| `fct_person_honour` | person × honour, as winner, player at the winning club, or its coach | grids ("won La Liga" × "played for Arsenal") |
| `fct_person_award` | person × award × year (player of the year, halls of fame, state orders) | trivia |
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

Honours come from Wikidata's season items, so `fct_honour.competition_qid` is a Wikidata ID, not a
`dim_competition` ID. `fct_person_honour` is derived: a player shares a club's title when a career spell covers
the whole season (by date when Wikidata has exact dates, else by year), which misses mid-season arrivals rather
than over-counting. National-team titles are not passed to players yet.

## Build a game on it

Game projects are separate dbt projects that read the published gold layer and use the `ebk` package:
sources for every gold table, plus macros for common game shapes. `examples/career_path_game` is a working
example (a daily "guess the player from their clubs" puzzle and grid-game cells), and CI builds it on every run.

`packages.yml`, pinned to a release tag:

```yaml
packages:
  - git: https://github.com/krstvc/elite-ball-knowledge.git
    subdirectory: packages/ebk
    revision: v1.0.0
```

`profiles.yml`, attaching the published data read-only (DuckDB fetches only the parts a query reads):

```yaml
my_game:
  target: dev
  outputs:
    dev:
      type: duckdb
      path: game.duckdb
      extensions: [httpfs]
      attach:
        - path: https://pub-b0dd435723bb4e90a419a059508b0acd.r2.dev/v1/latest/ebk.duckdb   # or v1/<YYYY-MM-DD>/
          alias: ebk
          read_only: true
```

Then `{{ source('ebk', 'dim_person') }}` and:

| Macro | Returns |
|---|---|
| `ebk.career_path(person_filter, min_clubs, include_loans)` | one row per person: senior clubs in order |
| `ebk.grid_cells(attributes, min_answers)` | attribute pairs with enough people in common (grid games) |
| `ebk.daily_pick(relation, id_column, game_key, day, n)` | the same pick for everyone on a given day |
| `ebk.fame_between(lo, hi, alias)` | difficulty filter on `fame_percentile` |

Each release folder also has `gold/<table>.parquet` for tools other than DuckDB, `manifest.json` (dbt
manifest) and `docs/index.html` (the dbt docs site with every column described):
https://pub-b0dd435723bb4e90a419a059508b0acd.r2.dev/v1/latest/docs/index.html

## Publishing

The weekly live build on `main` publishes to Cloudflare R2 (bucket `elite-ball-knowledge`): `v1/<YYYY-MM-DD>/` (a snapshot that never
changes) and `v1/latest/`. `v1` is the gold contract's major version; a breaking change publishes under `v2/`
and the package goes to `2.0.0`. A release is ~1 GB, most of it `fct_teammate_pair`.

One-time setup (the bucket, public r2.dev access and a 30-day lifecycle rule on `v1/20` are done):

1. Create an R2 API token with Object Read & Write on the bucket.
2. Add its keys as GitHub repo secrets `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`. Until then the
   publish step is skipped.
3. Run the build workflow by hand (Actions > build > Run workflow) on `main` to publish the first release.

Package a release locally with `uv run python scripts/export_release.py release/` after a `dbt build`.

## Sources

| Source | License | Status |
|---|---|---|
| Wikidata via QLever | CC0 | in use |
| openfootball (football.json, worldcup.json, euro.json) | CC0 | in use: leagues and cups from 2010-11, World Cups 1930-2026, Euro 2020/2024 |
| engsoccerdata | GPL-2+ | not used: publishing derived data may carry GPL obligations |

## License

MIT, see [LICENSE](LICENSE). Data from the sources keeps its own license (see Sources).
