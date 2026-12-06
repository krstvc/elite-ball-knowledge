-- People who were at the same team at the same time. Both directions are stored:
-- "teammates of X" is a filter on person_id.
-- Overlap is by year unless all four dates have month/day precision, then by date.
with spells as (
    select s.person_id, s.team_id, t.team_type, s.start_date, s.end_date, s.start_year, s.is_precise,
           s.end_year_effective as end_year_eff
    from {{ ref('int_career_spell_span') }} s
    left join {{ ref('dim_team') }} t using (team_id)
)

select
    a.person_id,
    b.person_id as teammate_id,
    a.team_id,
    min(a.team_type) as team_type,
    min(greatest(a.start_year, b.start_year)) as overlap_from_year,
    max(least(a.end_year_eff, b.end_year_eff)) as overlap_to_year,
    bool_or(a.is_precise and b.is_precise) as is_exact
from spells a
join spells b
    on a.team_id = b.team_id
    and a.person_id <> b.person_id
    and a.start_year <= b.end_year_eff
    and b.start_year <= a.end_year_eff
where not (a.is_precise and b.is_precise)
   or (a.start_date < b.end_date and b.start_date < a.end_date)
group by 1, 2, 3
