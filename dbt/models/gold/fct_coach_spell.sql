-- One coaching stint of a person at a team (club or national), in coaching-career order.
select
    s.coach_spell_id,
    s.person_id,
    s.team_id,
    t.team_type,
    s.role,
    row_number() over (partition by s.person_id order by s.start_date nulls last, s.end_date nulls last, s.coach_spell_id) as coaching_order,
    s.start_date,
    s.start_precision,
    year(s.start_date) as start_year,
    s.end_date,
    s.end_precision,
    year(s.end_date) as end_year
from {{ ref('stg_wikidata__coach_spell') }} s
left join {{ ref('dim_team') }} t using (team_id)
