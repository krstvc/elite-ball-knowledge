-- One row per competition season x winner, as Wikidata records it: league titles, cups, and individual
-- prizes run as seasons (e.g. a yearly Ballon d'Or item). winner_kind says whether the winner is a known team or
-- person. competition_id and season link to the match data (fct_match, fct_standing) when it covers that season.
-- team_id is the team players' careers are recorded on: Wikidata's winner is often the club association or the
-- multi-sport club ("FC Bayern München", part of FC Bayern Munich), so the winner and the items it is part of or
-- has as parts compete, and the one with the most career spells wins. Only teams of the winner's kind compete:
-- a women's or reserve team's title must not move to the men's first team it is part of.
with spells as (
    select team_id, count(*) as spells from {{ ref('fct_career_spell') }} group by 1
),

teams as (
    select w.season_id, w.competition_id, w.winner_id, c.team_id
    from {{ ref('stg_wikidata__season_winner') }} w, unnest(list_prepend(w.winner_id, w.related_ids)) as c(team_id)
    join spells s using (team_id)
    join {{ ref('dim_team') }} ct on ct.team_id = c.team_id
    left join {{ ref('dim_team') }} wt on wt.team_id = w.winner_id
    where wt.team_id is null or (ct.is_women = wt.is_women and ct.is_reserve = wt.is_reserve)
    qualify row_number() over (
        partition by w.season_id, w.competition_id, w.winner_id
        order by s.spells desc, c.team_id = w.winner_id desc, c.team_id
    ) = 1
),

honours as (
    select
        w.season_id,
        w.season_name,
        w.competition_id as competition_qid,
        w.competition_name,
        w.start_year,
        w.end_year,
        w.winner_id,
        coalesce(t.name, p.name, w.winner_name, w.winner_id) as winner_name,
        case when t.team_id is not null then 'team' when p.person_id is not null then 'person' else 'unknown' end as winner_kind,
        t.team_id
    from {{ ref('stg_wikidata__season_winner') }} w
    left join teams tw on tw.season_id = w.season_id and tw.competition_id = w.competition_id and tw.winner_id = w.winner_id
    left join {{ ref('dim_team') }} t on t.team_id = coalesce(tw.team_id, w.winner_id)
    left join {{ ref('dim_person') }} p on p.person_id = w.winner_id
),

-- openfootball names seasons "2023-24" (split years) or "2022" (calendar years, tournaments); Wikidata's season
-- dates can differ from the edition's name (Euro 2020 was played in 2021), so the label's year is a candidate too
match_seasons as (
    select h.season_id, h.competition_qid, h.winner_id, c.competition_id, s.season
    from honours h
    join {{ ref('dim_competition') }} c on c.competition_qid = h.competition_qid
    join (select distinct competition_id, season from {{ ref('fct_match') }}) s
      on s.competition_id = c.competition_id
     and s.season in (
        h.start_year || '-' || right(h.end_year::varchar, 2),
        h.start_year::varchar,
        regexp_extract(h.season_name, '(\d{4})', 1))
    qualify row_number() over (partition by h.season_id, h.competition_qid, h.winner_id order by s.season desc) = 1
),

with_seasons as (
    select h.*, m.competition_id, m.season,
        -- with the years, an edition's key: the "2020 NCAA tournament", played in 2021, is not the 2021 one
        regexp_extract(h.season_name, '\d{4}') as label_year
    from honours h
    left join match_seasons m using (season_id, competition_qid, winner_id)
),

-- A competition with one winner a season sometimes lists several for one edition: a lower division's season filed
-- under the top league ("2014–15 Segunda División" under La Liga), the runner-up next to the winner (Euro 2004), the
-- women's team next to the men's. The winner is the one on top of the final table, else the only one of the
-- competition's usual gender, else the only one whose season is named after the competition ("2014–15 La Liga").
-- When none of these singles one out, they are all contested.
edition_teams as (
    select
        h.competition_qid, h.start_year, h.end_year, h.label_year, h.team_id,
        any_value(t.is_women) as is_women,
        bool_or(s.team_id is not null) as tops_table,
        bool_or(
            trim(regexp_replace(regexp_replace({{ norm_name('h.season_name') }}, '\b(\d+|season)\b', ' ', 'g'), '\s+', ' ', 'g'))
            = trim(regexp_replace(regexp_replace({{ norm_name('h.competition_name') }}, '\b\d+\b', ' ', 'g'), '\s+', ' ', 'g'))
        ) as named_after_competition
    from with_seasons h
    join {{ ref('dim_team') }} t using (team_id)
    left join {{ ref('fct_standing') }} s
      on s.competition_id = h.competition_id and s.season = h.season and s.position = 1 and s.is_final and s.team_id = h.team_id
    where h.start_year is not null  -- no dates and no year in the name: no way to tell its edition
    group by all
),

-- one winner in 9 of 10 editions, and 5 editions or more; the gender most of its winners are
single_winner_competitions as (
    select competition_qid, avg(women) >= 0.5 as is_women
    from (
        select competition_qid, count(*) as winners, avg(is_women::int) as women
        from edition_teams group by competition_qid, start_year, end_year, label_year
    )
    group by 1
    having count(*) >= 5 and avg((winners = 1)::int) >= 0.9
),

contested as (
    select * from (
        select e.*, count(*) over edition as winners,
            rank() over (edition order by e.tops_table desc, e.is_women = c.is_women desc, e.named_after_competition desc) as rk
        from edition_teams e
        join single_winner_competitions c using (competition_qid)
        window edition as (partition by e.competition_qid, e.start_year, e.end_year, e.label_year)
    )
    where winners > 1
    qualify rk > 1 or sum((rk = 1)::int) over (partition by competition_qid, start_year, end_year, label_year) > 1
)

select h.* exclude (label_year), c.team_id is not null as is_contested
from with_seasons h
left join contested c
  on (c.competition_qid, c.start_year, c.end_year, c.label_year, c.team_id) = (h.competition_qid, h.start_year, h.end_year, h.label_year, h.team_id)
