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
)

select h.*, m.competition_id, m.season
from honours h
left join match_seasons m using (season_id, competition_qid, winner_id)
