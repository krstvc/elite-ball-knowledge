-- Career spells with an effective year range, for "who was at team X in year Y" questions.
with spells as (
    select
        s.*,
        p.death_date,
        year(p.birth_date) as birth_year,
        t.team_type,
        t.team_type = 'club' and not s.is_loan as is_club,
        t.team_type = 'club' and not s.is_loan and not t.is_reserve as is_senior_club
    from {{ ref('stg_wikidata__career_spell') }} s
    join {{ ref('stg_wikidata__person') }} p using (person_id)
    left join {{ ref('stg_wikidata__team') }} t using (team_id)
    where s.start_date is not null
),

with_next as (
    select
        *,
        -- the year the person's next senior club spell starts: an open-ended club spell ends by then
        min(case when is_senior_club then year(start_date) end) over (
            partition by person_id order by start_date, spell_id rows between 1 following and unbounded following
        ) as next_senior_club_year
    from spells
)

select
    spell_id,
    person_id,
    team_id,
    start_date,
    end_date,
    year(start_date) as start_year,
    -- shortcut: open-ended spell = still there if it started in the last 20 years and the person is alive,
    -- otherwise assume one season; a club spell ends when the next senior club spell starts, a loan after a
    -- season, an under-age national team at 23 and any spell at 40 (Wikidata rarely closes a retired player's
    -- last spell). Replace when a squad-per-season source lands.
    coalesce(
        year(end_date),
        -- least() skips nulls; greatest() keeps every cap from ending a spell before it starts
        greatest(year(start_date), least(
            case when year(start_date) >= year(current_date) - 20 and death_date is null
                 then year(current_date) else year(start_date) end,
            case when is_club then next_senior_club_year end,
            case when is_loan then year(start_date) + 1 end,
            case when team_type = 'national_youth' then birth_year + 23 end,
            birth_year + 40
        ))
    ) as end_year_effective,
    is_loan,
    coalesce(start_precision >= 10 and end_precision >= 10, false) as is_precise
from with_next
