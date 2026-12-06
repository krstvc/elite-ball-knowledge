-- One row per stint of a person at a team (club or national), in career order.
select
    s.spell_id,
    s.person_id,
    s.team_id,
    t.team_type,
    row_number() over (partition by s.person_id order by s.start_date nulls last, s.end_date nulls last, s.spell_id) as career_order,
    s.start_date,
    s.start_precision,
    year(s.start_date) as start_year,
    s.end_date,
    s.end_precision,
    year(s.end_date) as end_year,
    s.is_loan,
    s.appearances,
    s.goals
from {{ ref('stg_wikidata__career_spell') }} s
left join {{ ref('dim_team') }} t using (team_id)
