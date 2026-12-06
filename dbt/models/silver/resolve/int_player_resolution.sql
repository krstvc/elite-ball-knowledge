-- Player name as written in a match (goal or lineup) -> Wikidata person, searching only people with a career
-- spell at that team covering the match year. Best level wins; two people at the best level = ambiguous (null).
--   1 exact       same normalized words, any order        "MUELLER Thomas" = Thomas Müller
--   2 initial     same surname and first initial         "L. Laurent"   = Lucien Laurent
--   3 surname     one-word source name = surname         "Maschinot"    = André Maschinot
--   4 one_name    one-word source name = any name word   "ALISSON"      = Alisson Becker
--   5 name_only   no candidate at the team (Wikidata often lacks recent moves): a multi-word name that exactly one
--                 player in Wikidata has                  "Nadiem Amiri" at Mainz 2026
with appearances as (
    select
        case when g.is_own_goal then (case g.team_side when 1 then m.team2_id else m.team1_id end)
             else (case g.team_side when 1 then m.team1_id else m.team2_id end) end as team_id,
        year(m.match_date) as match_year,
        g.scorer_name as player_name
    from {{ ref('stg_openfootball__goal') }} g
    join {{ ref('int_match') }} m using (match_id)
    union
    select case l.team_side when 1 then m.team1_id else m.team2_id end, year(m.match_date), l.player_name
    from {{ ref('stg_openfootball__lineup') }} l
    join {{ ref('int_match') }} m using (match_id)
),

source_names as (
    select *, string_split(n, ' ') as words
    from (select *, {{ norm_name('player_name') }} as n from appearances)
    where team_id is not null and match_year is not null and n <> ''
),

person_names as (
    select person_id, n, string_split(n, ' ') as words
    from (select person_id, {{ norm_name('name') }} as n from {{ ref('stg_wikidata__person') }})
),

candidates as (
    select
        s.team_id, s.match_year, s.player_name, p.person_id,
        case
            when list_sort(p.words) = list_sort(s.words) then 1
            when len(s.words) > 1 and list_last(p.words) = list_last(s.words) and left(p.n, 1) = left(s.n, 1) then 2
            when len(s.words) = 1 and list_last(p.words) = s.n then 3
            when len(s.words) = 1 and list_contains(p.words, s.n) then 4
        end as level
    from source_names s
    join {{ ref('int_career_spell_span') }} sp
      on sp.team_id = s.team_id and s.match_year between sp.start_year and sp.end_year_effective
    join person_names p on p.person_id = sp.person_id
),

at_team as (
    select team_id, match_year, player_name, level, list(distinct person_id) as people
    from candidates
    where level is not null
    group by 1, 2, 3, 4
    qualify level = min(level) over (partition by team_id, match_year, player_name)
),

unique_names as (
    select n, min(person_id) as person_id
    from person_names
    where person_id in (select person_id from {{ ref('int_career_spell_span') }})
    group by 1
    having count(*) = 1
),

ranked as (
    select * from at_team
    union all
    select s.team_id, s.match_year, s.player_name, 5, [u.person_id]
    from source_names s
    join unique_names u on u.n = s.n
    anti join at_team a using (team_id, match_year, player_name)
    where len(s.words) > 1
)

select
    team_id,
    match_year,
    player_name,
    case when len(people) = 1 then people[1] end as person_id,
    case when len(people) > 1 then 'ambiguous'
         else ['exact', 'initial', 'surname', 'one_name', 'name_only'][level] end as match_method
from ranked
