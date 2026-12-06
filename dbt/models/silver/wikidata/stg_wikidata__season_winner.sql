-- One row per season x winner. Season years come from the season's dates, else from its label ("1993–94 ...").
with statements as (
    select
        {{ qid('season') }} as season_id,
        min(season_label) as season_name,
        min({{ qid('competition') }}) as competition_id,
        min(competition_label) as competition_name,
        {{ qid('winner') }} as winner_id,
        min(winner_label) as winner_name,
        min({{ wd_date('start_date') }}) as start_date,
        max({{ wd_date('end_date') }}) as end_date,
        min({{ wd_date('point_in_time') }}) as point_in_time
    from ({{ latest_load('wikidata', 'season_winner') }})
    group by season_id, winner_id
),

label_years as (
    select
        *,
        try_cast(regexp_extract(season_name, '(\d{4})', 1) as int) as label_y1,
        try_cast(regexp_extract(season_name, '\d{4}\s*[–/-]\s*(\d{2,4})\b', 1) as int) as label_y2
    from statements
)

select
    season_id, season_name, competition_id, competition_name, winner_id, winner_name, start_date, end_date, point_in_time,
    coalesce(year(start_date), year(point_in_time), label_y1) as start_year,
    coalesce(
        year(end_date),
        -- "1999–00": two-digit end year, in the century after the start year if it wraps
        case when label_y2 < 100 then label_y1 + (label_y2 - label_y1 % 100 + 100) % 100 else label_y2 end,
        year(point_in_time),
        year(start_date),
        label_y1
    ) as end_year
from label_years
