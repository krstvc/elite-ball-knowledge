{{ config(severity = 'warn') }}
-- Seasons with several winning teams in a competition that almost always has one. Usually a mistake on the
-- season item (Euro 2004 lists Portugal, the runner-up, next to Greece); fix on Wikidata. Competitions that
-- regularly have several (Intertoto Cup, leagues split into groups) are left out.
with seasons as (
    select competition_qid, season_id, min(season_name) as season_name,
           count(distinct team_id) as winners, list(distinct winner_name order by winner_name) as winner_names
    from {{ ref('fct_honour') }}
    where winner_kind = 'team'
    group by 1, 2
),

competitions as (
    select competition_qid, count(*) as seasons, avg((winners = 1)::int) as single_winner_share
    from seasons group by 1
)

select s.competition_qid, s.season_id, s.season_name, s.winner_names
from seasons s
join competitions c using (competition_qid)
where s.winners > 1 and c.seasons >= 5 and c.single_winner_share >= 0.9
