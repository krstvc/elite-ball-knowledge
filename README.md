# Elite Ball Knowledge (ebk)

A football knowledge base for building football games and quizzes: career-path puzzles, grids,
"who are ya", connections, higher/lower. Rebuilt weekly from open data, published as one DuckDB file that
games query over HTTPS, with a dbt package for building game data on top.

What's in it: ~400k football people and 1.1M career stints, 28k coaching stints, 22k title winners,
10k family links, 97k match results with goals and lineups where the source has them. Every person, team
and nation is identified by its Wikidata QID.

## Try it

With the [DuckDB CLI](https://duckdb.org/docs/installation/), no download needed:

```sql
ATTACH 'https://pub-b0dd435723bb4e90a419a059508b0acd.r2.dev/v1/latest/ebk.duckdb' AS ebk (READ_ONLY);

-- Messi's clubs
SELECT t.name, s.start_year
FROM ebk.gold.fct_career_spell s JOIN ebk.gold.dim_team t USING (team_id)
WHERE s.person_id = 'Q615' AND t.team_type = 'club' AND NOT t.is_reserve
ORDER BY s.career_order;
```

Every table and column is described in the [docs site](https://pub-b0dd435723bb4e90a419a059508b0acd.r2.dev/v1/latest/docs/index.html).

## Build a game on it

A game is its own dbt project that reads the published data and uses the `ebk` package: sources for every
gold table, plus macros for common game shapes. [`examples/career_path_game`](examples/career_path_game) is a
working one: a daily "guess the player from their clubs" puzzle written as JSON, and grid-game cells.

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
| `ebk.career_path(person_filter, min_clubs, include_loans, include_undated)` | one row per person: senior clubs in order (by default only careers with every spell dated) |
| `ebk.grid_cells(attributes, min_answers)` | attribute pairs with enough people in common (grid games) |
| `ebk.daily_pick(relation, id_column, game_key, day, n)` | the same pick for everyone on a given day |
| `ebk.fame_between(lo, hi, alias)` | difficulty filter on `fame_percentile` |

Releases live at `v1/latest/` (refreshed weekly) and `v1/<YYYY-MM-DD>/` (fixed snapshots, kept 30 days).
`v1` is the gold contract's major version: a breaking change publishes under `v2/` with package `2.0.0`.
Each release folder has `ebk.duckdb`, `gold/<table>.parquet` for tools other than DuckDB, `manifest.json`
(the dbt manifest) and `docs/index.html`.

## Gold models

| Model | Grain | Powers |
|---|---|---|
| `dim_person` | person: players, managers, and their relatives | who-are-ya, search, difficulty via `fame_percentile` |
| `dim_team` | club / national / national_youth team (plus futsal, beach soccer and other sports' teams football people also played for) | grids, filters (`team_type`, `is_reserve`, `is_women`) |
| `dim_nation` | country, incl. dissolved | nationality questions |
| `dim_competition` | competition with match data (`en.1`, `worldcup`, `uefa.cl`…) | filters |
| `fct_career_spell` | person × team stint, in `career_order` | career path, grids |
| `fct_coach_spell` | person × team coaching stint (head coach, caretaker, assistant…) | "managed by", manager career path |
| `fct_teammate_pair` | person × teammate × team, both directions | connections, "played with" |
| `fct_person_relation` | family edge, both directions | "sons of", "brothers who…" |
| `fct_person_fact` | long-tail trivia (nickname, birthplace, height, shirt number, other sport) | obscure trivia |
| `fct_person_award` | person × award × year (player of the year, halls of fame, state orders) | trivia |
| `fct_honour` | competition season × winner (league titles, cups) | "who won the 1999 Champions League" |
| `fct_person_honour` | person × honour, as winner, player at the winning club, or its coach | grids ("won La Liga" × "played for Arsenal") |
| `fct_match` | match: score after 90/120 min, half-time, penalties, `winner_side` | results quizzes, higher/lower |
| `fct_match_goal` | goal: minute, penalty, own goal, `scorer_id` | "who scored in the final" |
| `fct_match_lineup` | player in a match lineup (starter/bench, captain) | squad quizzes |
| `fct_standing` | league table row, computed from results (`is_final` once every match is played) | "who finished 3rd" |
| `coverage` | competition × season: matches, goals, lineups and how many resolved to IDs | knowing what to trust |

Things to know:

- **Match on IDs, not names.** Labels are Wikidata's: Real Madrid is "Real Madrid Club de Fútbol".
- **Match data is name-matched.** openfootball gives names; silver resolves teams by label or alias in 8
  languages, scoped to the competition's countries, and players by name among those with a career spell at
  that team that year. Unmatched names keep a null ID. Check `coverage`: World Cup scorers resolve ~93%,
  recent league seasons 30-80% (Wikidata lags on current squads).
- **Fame is recent.** `fame_percentile` ranks football people by `pageviews_month_median`, the views of their
  Wikipedia articles in every language in a typical month of the last 12, so current stars rank above retired
  players with more articles, and a one-month spike doesn't count. `pageviews_12m` is the plain total;
  `fame_score` (number of Wikimedia articles) measures fame over a whole career if you want that instead.
- **Honours are Wikidata's.** `fct_honour.competition_qid` is a Wikidata ID; `competition_id` and `season`
  link a title to `fct_match` / `fct_standing` when match data covers that season. `team_id` is the team
  careers are recorded on, which can differ from Wikidata's `winner_id` (e.g. a multi-sport club).
  `fct_person_honour` is derived: a player shares a club title when a career spell covers the whole season, so
  mid-season arrivals are missed rather than wrongly counted. A season on loan at another club doesn't count, and
  neither does a youth competition the club's youth side won. When a competition with one winner a season lists
  two for the same edition (a lower division's season filed under the top league), `is_contested` marks the one
  that isn't on top of the final table, of the competition's gender, or named after it; if nothing tells them
  apart, it marks both. Contested titles go to no player. A national-team title goes to the players in that
  tournament's lineups, so only tournaments with lineups count (every World Cup).

## How it works

Medallion layers in dbt on DuckDB:

- **bronze**: raw source snapshots, `bronze/<source>/<entity>/load_date=…/data.parquet`, never edited
- **silver**: `stg_<source>__<entity>` (typed, deduped, newest snapshot) and `resolve/` (names → QIDs)
- **gold**: the contract-enforced, public tables above

| Path | What |
|---|---|
| `ingest/` | Wikidata (SPARQL pages through QLever's public endpoint), openfootball and Wikipedia page-view loaders, with tests |
| `dbt/` | the platform project: silver, gold, seeds, unit tests, golden-fact tests |
| `packages/ebk/` | the dbt package games install |
| `examples/career_path_game/` | an example game, built by CI as an end-to-end test of the package |
| `scripts/export_release.py` | packages gold into a release folder |
| `fixtures/bronze/` | a small committed sample, so CI and newcomers build without the network |

CI (`.github/workflows/build.yml`) builds the sample and the example game on every push and PR. Weekly
(Mondays, with a Thursday catch-up), and on manual runs, it ingests live, rebuilds, and publishes to
Cloudflare R2 (bucket `elite-ball-knowledge`, keys in repo secrets `R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY`).

QLever's public endpoint allows each client 600s of query time per hour, and a full Wikidata load takes
longer than GitHub's 6h job limit. So the live build keeps bronze on R2 (`bronze/`, newest snapshot per table)
between runs: it fetches the tables more than 5 days old (Wikipedia article titles: 28 days), stalest first,
stops in time to build, and saves what it got even if a later step fails. Tables it didn't reach keep their
previous snapshot until the next run. Page views are kept the same way, one file per month for the last 12: a
month's dump is 3.9 GB and takes 15-30 minutes, so a run adds one or two while the first year fills in, then
one a month.

## Build it yourself

On the committed sample (~4k famous people, every World Cup and Euro, two seasons of league football):

```bash
uv sync
mkdir -p data && cp -R fixtures/bronze data/
cd dbt && uv run dbt build --profiles-dir .
```

Then query `data/warehouse.duckdb`, schema `gold`. Set `EBK_DATA_DIR` to keep data somewhere other than `data/`.

Fresh data:

```bash
uv run python ingest/wikidata.py --min-sitelinks 40   # famous-people sample, ~3 min
uv run python ingest/wikidata.py                      # everyone, hours (QLever's hourly query budget)
uv run python ingest/openfootball.py                  # all openfootball matches, seconds
uv run python ingest/pageviews.py                     # last 12 months of page views, 15-30 min per month
uv run python -m unittest discover -s ingest          # ingest tests
uv run python scripts/export_release.py release/      # package a release after dbt build
```

## Sources

| Source | License | Status |
|---|---|---|
| Wikidata via QLever | CC0 | in use: people, teams, careers, coaches, family, trivia, honours, awards |
| Wikimedia page views (pageview complete dumps) | CC0 | in use: fame (`pageviews_12m`, `fame_percentile`) |
| openfootball (football.json, worldcup.json, euro.json) | CC0 | in use: leagues and cups from 2010-11, World Cups 1930-2026, Euro 2020/2024 |
| engsoccerdata | GPL-2+ | not used: publishing derived data may carry GPL obligations |

## License

MIT, see [LICENSE](LICENSE). Data from the sources keeps its own license (see Sources).
