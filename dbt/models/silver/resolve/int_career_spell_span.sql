-- Career spells with an effective year range, for "who was at team X in year Y" questions.
select
    s.spell_id,
    s.person_id,
    s.team_id,
    s.start_date,
    s.end_date,
    year(s.start_date) as start_year,
    -- shortcut: open-ended spell = still there if it started in the last 20 years and the person is alive,
    -- otherwise assume one season. Replace when a squad-per-season source lands.
    coalesce(
        year(s.end_date),
        case when year(s.start_date) >= year(current_date) - 20 and p.death_date is null
             then year(current_date) else year(s.start_date) end
    ) as end_year_effective,
    coalesce(s.start_precision >= 10 and s.end_precision >= 10, false) as is_precise
from {{ ref('stg_wikidata__career_spell') }} s
join {{ ref('stg_wikidata__person') }} p using (person_id)
where s.start_date is not null
