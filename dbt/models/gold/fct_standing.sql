-- League tables computed from results, for competitions whose table is plain round-robin (has_standings).
-- shortcut: no points deductions (e.g. Everton -8 in 2023-24) and ties broken by goal difference then goals
-- scored only, not head-to-head; add a deductions seed / per-league rules if a game needs exact tables.
with league_matches as (
    select m.*
    from {{ ref('fct_match') }} m
    join {{ ref('dim_competition') }} c using (competition_id)
    where c.has_standings
      and m.is_played
      -- playoffs and finals in league files are not part of the table
      and not regexp_matches(coalesce(m.round, ''), '(?i)play-?off|final|semi|quarter|relegation|promotion|qualif')
),

-- a season with unplayed matches is in progress, or its source stopped updating
seasons as (
    select competition_id, season, bool_and(is_played) as is_final
    from {{ ref('fct_match') }}
    group by 1, 2
),

team_rows as (
    select competition_id, season, team1_id as team_id, team1_name as team_name, ft1 as gf, ft2 as ga from league_matches
    union all
    select competition_id, season, team2_id, team2_name, ft2, ft1 from league_matches
),

totals as (
    select
        competition_id, season, team_name,
        any_value(team_id) as team_id,
        count(*)::int as played,
        (count(*) filter (where gf > ga))::int as won,
        (count(*) filter (where gf = ga))::int as drawn,
        (count(*) filter (where gf < ga))::int as lost,
        sum(gf)::int as goals_for,
        sum(ga)::int as goals_against
    from team_rows
    group by 1, 2, 3
)

select
    competition_id,
    season,
    row_number() over (
        partition by competition_id, season
        order by 3 * won + drawn desc, goals_for - goals_against desc, goals_for desc, team_name
    )::int as position,
    team_id,
    team_name,
    played, won, drawn, lost, goals_for, goals_against,
    goals_for - goals_against as goal_difference,
    3 * won + drawn as points,
    s.is_final
from totals
join seasons s using (competition_id, season)
