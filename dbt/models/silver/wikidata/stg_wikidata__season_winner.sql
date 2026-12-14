-- One row per season x competition x winner (a season can count for two competitions: "1968–69 Bundesliga"
-- is also a German football championship season). Season years come from the season's dates, else from its label ("1993–94 ...").
-- A team listed as a winner but placed lower ("results": runner-up) is left out.
with statements as (
    select
        {{ qid('season') }} as season_id,
        coalesce(min(season_label), min(season_label_mul)) as season_name,
        {{ qid('competition') }} as competition_id,
        coalesce(min(competition_label), min(competition_label_mul)) as competition_name,
        {{ qid('winner') }} as winner_id,
        coalesce(min(winner_label), min(winner_label_mul)) as winner_name,
        coalesce(list(distinct {{ qid('related') }} order by {{ qid('related') }}) filter (where {{ qid('related') }} is not null), []) as related_ids,
        min({{ wd_date('start_date') }}) as start_date,
        max({{ wd_date('end_date') }}) as end_date,
        min({{ wd_date('point_in_time') }}) as point_in_time
    -- union by name: a snapshot fetched before the query asked for result has no such column
    from ({{ latest_load('wikidata', 'season_winner') }} union all by name select null::varchar as result where false)
    where {{ qid('winner') }} is not null
      -- listed as a winner but placed lower: runner-up, second place, third place (2008 Club World Cup, Euro 2004)
      and coalesce({{ qid('result') }}, '') not in ('Q3275569', 'Q33965523', 'Q33965792')
    group by season_id, competition_id, winner_id
),

label_years as (
    select
        *,
        try_cast(regexp_extract(season_name, '(\d{4})', 1) as int) as label_y1,
        try_cast(regexp_extract(season_name, '\d{4}\s*[–/-]\s*(\d{2,4})\b', 1) as int) as label_y2
    from statements
)

select
    season_id, season_name, competition_id, competition_name, winner_id, winner_name, related_ids, start_date, end_date, point_in_time,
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
