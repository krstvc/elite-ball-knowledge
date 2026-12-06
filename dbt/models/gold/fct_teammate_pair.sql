-- People who were at the same team at the same time. Both directions are stored:
-- "teammates of X" is a filter on person_id.
-- Overlap is by year unless all four dates have month/day precision, then by date.
with spells as (
    select
        s.person_id, s.team_id, s.team_type, s.start_date, s.end_date, s.start_year,
        coalesce(s.start_precision >= 10 and s.end_precision >= 10, false) as is_precise,
        -- shortcut: open-ended spell = still there if it started in the last 20 years and the person is alive,
        -- otherwise assume one season. Replace when a squad-per-season source lands (Phase 2/5).
        coalesce(
            s.end_year,
            case when s.start_year >= year(current_date) - 20 and p.death_date is null
                 then year(current_date) else s.start_year end
        ) as end_year_eff
    from {{ ref('fct_career_spell') }} s
    join {{ ref('dim_person') }} p using (person_id)
    where s.start_year is not null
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
