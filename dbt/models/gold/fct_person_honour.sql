-- Honours per person: won it themselves (via = winner), or were at the winning club as a player or head coach.
-- A player counts when the spell covers the whole season (or the day of a one-off final): by date when both
-- are precise, else by year
-- (spell from the season's start year or earlier to its end year or later). Conservative: mid-season
-- arrivals with year-only dates are missed rather than over-counted.
-- shortcut: national-team titles are not passed to players (a national-team spell is not a tournament squad);
-- use World Cup / Euro lineups for that once competitions are crosswalked to Wikidata.
with honours as (
    select h.*, w.start_date as season_start, w.end_date as season_end, w.point_in_time as season_day
    from {{ ref('fct_honour') }} h
    join {{ ref('stg_wikidata__season_winner') }} w using (season_id, winner_id)
),

team_honours as (
    select h.* from honours h
    join {{ ref('dim_team') }} t on t.team_id = h.winner_id
    where t.team_type = 'club'
),

players as (
    select s.person_id, h.season_id, h.winner_id as team_id, 'player' as via
    from team_honours h
    join {{ ref('int_career_spell_span') }} s on s.team_id = h.winner_id
    where case
        when s.is_precise and h.season_start is not null and h.season_end is not null
            then s.start_date <= h.season_start and coalesce(s.end_date, current_date) >= h.season_end
        when s.is_precise and h.season_day is not null
            then h.season_day between s.start_date and coalesce(s.end_date, current_date)
        else s.start_year <= h.start_year and s.end_year_effective >= h.end_year
    end
),

coaches as (
    select c.person_id, h.season_id, h.winner_id as team_id, 'coach' as via
    from team_honours h
    join {{ ref('stg_wikidata__coach_spell') }} c on c.team_id = h.winner_id
    where c.role in ('head_coach', 'caretaker', 'player_coach')
      and year(c.start_date) <= h.end_year
      and coalesce(year(c.end_date), year(current_date)) >= h.end_year
),

winners as (
    select winner_id as person_id, season_id, null as team_id, 'winner' as via
    from honours where winner_kind = 'person'
)

select distinct
    x.person_id,
    x.season_id,
    h.season_name,
    h.competition_qid,
    h.competition_name,
    h.end_year,
    x.team_id,
    x.via
from (select * from players union all select * from coaches union all select * from winners) x
join {{ ref('fct_honour') }} h on h.season_id = x.season_id and h.winner_id = coalesce(x.team_id, x.person_id)
where x.person_id in (select person_id from {{ ref('dim_person') }})
