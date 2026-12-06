-- One row per goal. team_* = the side credited; scorer_team_id differs from team_id for own goals.
with goals as (
    select
        g.*,
        m.match_date,
        case g.team_side when 1 then m.team1_id else m.team2_id end as team_id,
        case
            when g.is_own_goal then (case g.team_side when 1 then m.team2_id else m.team1_id end)
            else (case g.team_side when 1 then m.team1_id else m.team2_id end)
        end as scorer_team_id
    from {{ ref('stg_openfootball__goal') }} g
    join {{ ref('int_match') }} m using (match_id)
)

select
    g.goal_id,
    g.match_id,
    g.team_side,
    g.team_id,
    g.scorer_team_id,
    g.scorer_name,
    p.person_id as scorer_id,
    coalesce(p.match_method, 'unresolved') as scorer_match_method,
    g.minute,
    g.minute_int,
    g.stoppage_minute,
    g.is_penalty,
    g.is_own_goal
from goals g
left join {{ ref('int_player_resolution') }} p
    on p.player_name = g.scorer_name
    and p.match_year = year(g.match_date)
    and p.team_id = g.scorer_team_id
