-- One row per match. Score comes either as {"ft": [a, b], "ht", "et", "p"} or as a bare [a, b] full-time list.
with files as (
    select
        *,
        split_part(path, '/', 1) as season,
        regexp_replace(regexp_extract(path, '([^/]+)\.json$', 1), '-full$', '') as competition_id,
        path like '%-full.json' as is_full,
        match_json::json as j
    from ({{ latest_load('openfootball', 'match') }})
),

-- plain and -full files hold the same matches; -full adds goals and lineups, so it wins when both exist
preferred as (
    select * from files
    qualify dense_rank() over (partition by competition_id, season order by is_full desc) = 1
),

parsed as (
    select
        competition_id,
        season,
        try_cast(left(season, 4) as int) as season_start_year,
        path as source_path,
        match_index,
        j ->> '$.round' as round,
        j ->> '$.group' as group_name,
        -- a split season's spring dates written with the start year (en.3 2025-26 has 2025-01-01 for 2026-01-01):
        -- a date before June of the start year moves forward a year
        case
            when season like '____-__' and try_cast(j ->> '$.date' as date) < make_date(try_cast(left(season, 4) as int), 6, 1)
                then try_cast(j ->> '$.date' as date) + interval 1 year
            else try_cast(j ->> '$.date' as date)
        end::date as match_date,
        j ->> '$.time' as kickoff_time,
        j ->> '$.team1' as team1_name,
        j ->> '$.team2' as team2_name,
        try_cast(coalesce(j ->> '$.score.ft[0]', j ->> '$.score[0]') as int) as ft1,
        try_cast(coalesce(j ->> '$.score.ft[1]', j ->> '$.score[1]') as int) as ft2,
        try_cast(j ->> '$.score.ht[0]' as int) as ht1,
        try_cast(j ->> '$.score.ht[1]' as int) as ht2,
        try_cast(j ->> '$.score.et[0]' as int) as et1,
        try_cast(j ->> '$.score.et[1]' as int) as et2,
        try_cast(j ->> '$.score.p[0]' as int) as pen1,
        try_cast(j ->> '$.score.p[1]' as int) as pen2,
        j ->> '$.ground' as venue,
        try_cast(j ->> '$.attendance' as int) as attendance,
        j
    from preferred
),

listed_once as (
    select * from parsed
    -- some source files list a match twice (e.g. en.4 2025-26); keep the first listing
    qualify row_number() over (
        partition by competition_id, season, coalesce(match_date::varchar, round), team1_name, team2_name order by match_index
    ) = 1
)

select
    -- no date in the ID, so a rescheduled match keeps it; the same home team twice in one round (a replay) is
    -- numbered by date
    md5(concat_ws('|', competition_id, season, round, team1_name, team2_name, nullif(row_number() over (
        partition by competition_id, season, round, team1_name, team2_name order by match_date, match_index
    ), 1))) as match_id,
    *
from listed_once
