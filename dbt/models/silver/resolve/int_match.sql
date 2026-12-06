-- Matches with both teams resolved to Wikidata teams (null when unresolved).
select
    m.*,
    t1.team_id as team1_id,
    t2.team_id as team2_id
from {{ ref('stg_openfootball__match') }} m
left join {{ ref('int_team_resolution') }} t1 on t1.competition_id = m.competition_id and t1.team_name = m.team1_name
left join {{ ref('int_team_resolution') }} t2 on t2.competition_id = m.competition_id and t2.team_name = m.team2_name
