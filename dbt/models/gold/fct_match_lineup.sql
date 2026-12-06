-- One row per player named in a match squad (starters and bench).
select
    l.match_id,
    l.team_side,
    case l.team_side when 1 then m.team1_id else m.team2_id end as team_id,
    l.player_name,
    p.person_id,
    coalesce(p.match_method, 'unresolved') as match_method,
    l.role,
    l.is_captain
from {{ ref('stg_openfootball__lineup') }} l
join {{ ref('int_match') }} m using (match_id)
left join {{ ref('int_player_resolution') }} p
    on p.player_name = l.player_name
    and p.match_year = year(m.match_date)
    and p.team_id = case l.team_side when 1 then m.team1_id else m.team2_id end
