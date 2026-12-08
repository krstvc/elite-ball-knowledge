-- One row per coaching stint. A stint is often stated twice, on the person (P6087) and on the team (P286), with
-- different date precision: keep one per person, team, role and years, with the most precise dates, and drop an
-- undated stint when the pair has a dated one.
with statements as (
    select
        {{ qid('person') }} as person_id,
        {{ qid('team') }} as team_id,
        case
            when role_label is null or regexp_matches(role_label, '(?i)^(head coach|coach|manager)$') then 'head_coach'
            when regexp_matches(role_label, '(?i)caretaker|interim|acting') then 'caretaker'
            when regexp_matches(role_label, '(?i)player.coach') then 'player_coach'
            when regexp_matches(role_label, '(?i)assistant|goalkeeper|fitness') then 'assistant'
            else 'other'
        end as role,
        {{ wd_date('start_date') }} as start_date,
        coalesce(cast(start_precision as int), 0) as start_precision,
        {{ wd_date('end_date') }} as end_date,
        coalesce(cast(end_precision as int), 0) as end_precision
    from ({{ latest_load('wikidata', 'coach_spell') }})
    where {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }}) and {{ qid('team') }} is not null
),

stints as (
    select
        person_id, team_id, role, year(start_date) as start_year, year(end_date) as end_year,
        arg_max(start_date, start_precision) as start_date,
        max(start_precision) as start_precision,
        arg_max(end_date, end_precision) as end_date,
        max(end_precision) as end_precision
    from statements
    group by 1, 2, 3, 4, 5
)

select
    md5(concat_ws('|', person_id, team_id, role, coalesce(start_year::varchar, ''), coalesce(end_year::varchar, ''))) as coach_spell_id,
    person_id, team_id, role, start_date, nullif(start_precision, 0) as start_precision, end_date, nullif(end_precision, 0) as end_precision
from stints
qualify start_year is not null or end_year is not null
     or not bool_or(start_year is not null or end_year is not null) over (partition by person_id, team_id)
