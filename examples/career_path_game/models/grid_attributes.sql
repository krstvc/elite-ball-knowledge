-- What a grid row or column can ask about a well-known player: a club they played for, a nation they
-- represent, a competition they won.
with people as (
    select person_id from {{ source('ebk', 'dim_person') }} where is_player and {{ ebk.fame_between(0.9, 1) }}
),

top_clubs as (
    select team_id, name from {{ source('ebk', 'dim_team') }}
    where team_type = 'club' and not is_reserve and not is_women
    order by fame_score desc limit 100
)

select distinct s.person_id, 'club:' || c.team_id as attr_id, 'Played for ' || c.name as attr_name
from {{ source('ebk', 'fct_career_spell') }} s
join top_clubs c using (team_id)
where s.person_id in (select person_id from people)
union all
select distinct p.person_id, 'nation:' || n.nation_id, 'Nationality: ' || n.name
from {{ source('ebk', 'dim_person') }} p, unnest(p.nation_ids) as u(nation_id)
join {{ source('ebk', 'dim_nation') }} n using (nation_id)
where p.person_id in (select person_id from people)
union all
select distinct h.person_id, 'won:' || h.competition_qid, 'Won: ' || h.competition_name
from {{ source('ebk', 'fct_person_honour') }} h
where h.person_id in (select person_id from people) and h.competition_name is not null
