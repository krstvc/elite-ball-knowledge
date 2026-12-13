-- Honours per person: won it themselves (via = winner), or were at the winning team as a player or head coach.
-- Club titles: a player counts when a career spell covers the whole season (or the day of a one-off final), by
-- date when both are precise, else by year (spell from the season's start year or earlier to its end year or
-- later). Conservative: mid-season arrivals with year-only dates are missed rather than over-counted, and so is a
-- season that ended with the player on loan at another club. A youth competition's winner is often recorded as the club itself: its
-- first-team players and coaches did not win it. Nor does anyone share a contested title (see fct_honour).
-- National-team titles: a player counts when they are in a lineup of the winning team in that tournament (a
-- national-team spell is not a tournament squad), so only tournaments with lineups count (all World Cups).
with honours as (
    select
        h.*, w.start_date as season_start, w.end_date as season_end, w.point_in_time as season_day, t.team_type,
        regexp_matches(concat_ws(' ', h.competition_name, h.season_name), '(?i)\byouth\b|\bU-?\d{2}\b|\bunder-\d|\bsub-\d|\bprimavera\b|\bjuvenil')
            and not coalesce(t.is_reserve, false) as is_youth_at_first_team
    from {{ ref('fct_honour') }} h
    join {{ ref('stg_wikidata__season_winner') }} w
      on w.season_id = h.season_id and w.competition_id = h.competition_qid and w.winner_id = h.winner_id
    left join {{ ref('dim_team') }} t on t.team_id = h.team_id
    where not h.is_contested
),

club_players as (
    select s.person_id, h.season_id, h.competition_qid, h.winner_id, h.team_id, 'player' as via
    from honours h
    join {{ ref('int_career_spell_span') }} s on s.team_id = h.team_id
    where h.team_type = 'club' and not h.is_youth_at_first_team
      and case
        when s.is_precise and h.season_start is not null and h.season_end is not null
            then s.start_date <= h.season_start and coalesce(s.end_date, current_date) >= h.season_end
        when s.is_precise and h.season_day is not null
            then h.season_day between s.start_date and coalesce(s.end_date, current_date)
        else s.start_year <= h.start_year and s.end_year_effective >= h.end_year
      end
      and not exists (  -- on loan at another club when the season was decided
        select 1 from {{ ref('int_career_spell_span') }} l
        where l.person_id = s.person_id and l.is_loan and l.team_id <> h.team_id
          and case
            when l.is_precise and coalesce(h.season_end, h.season_day) is not null
                then coalesce(h.season_end, h.season_day) between l.start_date and l.end_date
            -- by the season's final year: some season items start a year early (2012–13 Europa League: 2011)
            else l.start_year <= greatest(h.start_year, h.end_year - 1) and l.end_year_effective >= h.end_year
          end
      )
),

squad_players as (
    select l.person_id, h.season_id, h.competition_qid, h.winner_id, h.team_id, 'player' as via
    from honours h
    join {{ ref('fct_match') }} m on m.competition_id = h.competition_id and m.season = h.season
    join {{ ref('fct_match_lineup') }} l on l.match_id = m.match_id and l.team_id = h.team_id
    where h.team_type = 'national' and l.person_id is not null
),

-- an open-ended coaching stint ends when the coach's next one starts; one that started over 20 years ago, or whose
-- coach died, lasts a season (as in int_career_spell_span)
coach_spells as (
    select
        c.*,
        coalesce(year(c.end_date), greatest(year(c.start_date), least(
            case when year(c.start_date) >= year(current_date) - 20 and p.death_date is null
                 then year(current_date) else year(c.start_date) end,
            -- a stint starting the same day (a second role at the club) does not end it
            min(year(c.start_date)) over (
                partition by c.person_id order by c.start_date range between interval 1 day following and unbounded following
            )
        ))) as end_year_effective
    from {{ ref('stg_wikidata__coach_spell') }} c
    left join {{ ref('dim_person') }} p using (person_id)
    where c.role in ('head_coach', 'caretaker', 'player_coach') and c.start_date is not null
),

coaches as (
    select c.person_id, h.season_id, h.competition_qid, h.winner_id, h.team_id, 'coach' as via
    from honours h
    join coach_spells c on c.team_id = h.team_id
    where h.team_type in ('club', 'national') and not h.is_youth_at_first_team
      and year(c.start_date) <= h.end_year
      and c.end_year_effective >= h.end_year
),

winners as (
    select winner_id as person_id, season_id, competition_qid, winner_id, null as team_id, 'winner' as via
    from honours where winner_kind = 'person'
)

select distinct
    x.person_id,
    x.season_id,
    h.season_name,
    h.competition_qid,
    h.competition_name,
    h.competition_id,
    h.season,
    h.end_year,
    x.team_id,
    x.via
from (
    select * from club_players union all select * from squad_players
    union all select * from coaches union all select * from winners
) x
join {{ ref('fct_honour') }} h
  on h.season_id = x.season_id and h.competition_qid = x.competition_qid and h.winner_id = x.winner_id
where x.person_id in (select person_id from {{ ref('dim_person') }})
