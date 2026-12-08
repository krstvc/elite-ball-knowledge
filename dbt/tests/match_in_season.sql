-- Every match is dated inside its season: a split season (2025-26) from June of the start year to August of the
-- end year, a calendar season (2025) from January to March of the next year (Brazil's 2020 ran into 2021).
-- A failure is usually a source file with the wrong year on some dates.
select competition_id, season, match_date, team1_name, team2_name
from {{ ref('fct_match') }}
where competition_id <> 'euro'  -- Euro 2020 was played in 2021
  and case
    when season like '____-__' then match_date not between make_date(season_start_year, 6, 1) and make_date(season_start_year + 1, 8, 31)
    else match_date not between make_date(season_start_year, 1, 1) and make_date(season_start_year + 1, 3, 31)
  end
