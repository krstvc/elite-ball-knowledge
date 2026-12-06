-- What the knowledge base holds per competition season, so game builders know what they can rely on.
with goals as (
    select match_id, count(*) as goals, count(scorer_id) as scorers_resolved
    from {{ ref('fct_match_goal') }} group by 1
),

lineups as (
    select match_id, count(*) as players, count(person_id) as players_resolved
    from {{ ref('fct_match_lineup') }} group by 1
)

select
    m.competition_id,
    m.season,
    min(m.match_date) as first_match_date,
    max(m.match_date) as last_match_date,
    count(*)::int as matches,
    (count(*) filter (where m.is_played))::int as matches_played,
    avg(case when m.team1_id is not null and m.team2_id is not null then 1 else 0 end)::double as pct_teams_resolved,
    count(g.match_id)::int as matches_with_goals,
    coalesce(sum(g.goals), 0)::int as goals,
    (sum(g.scorers_resolved) / nullif(sum(g.goals), 0))::double as pct_scorers_resolved,
    count(l.match_id)::int as matches_with_lineups,
    (sum(l.players_resolved) / nullif(sum(l.players), 0))::double as pct_lineup_players_resolved
from {{ ref('fct_match') }} m
left join goals g using (match_id)
left join lineups l using (match_id)
group by 1, 2
