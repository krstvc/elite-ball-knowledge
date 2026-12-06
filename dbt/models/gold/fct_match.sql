-- One row per match, including scheduled ones (is_played = false). team1/team2 are as listed by the source:
-- home/away in leagues, but tournament matches are often at neutral venues.
select
    match_id,
    competition_id,
    season,
    season_start_year,
    round,
    group_name,
    match_date,
    kickoff_time,
    team1_id,
    team2_id,
    team1_name,
    team2_name,
    coalesce(et1, ft1) as team1_score,
    coalesce(et2, ft2) as team2_score,
    ht1, ht2, ft1, ft2, et1, et2, pen1, pen2,
    coalesce(et1, ft1) is not null as is_played,
    case
        when pen1 > pen2 then 1 when pen2 > pen1 then 2
        when coalesce(et1, ft1) > coalesce(et2, ft2) then 1
        when coalesce(et2, ft2) > coalesce(et1, ft1) then 2
        when coalesce(et1, ft1) is not null then 0
    end as winner_side,
    venue,
    attendance
from {{ ref('int_match') }}
