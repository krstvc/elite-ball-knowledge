-- Real-world facts the knowledge base must always know. Returns the facts that are missing.
with expected_spells(person_id, team_id, note) as (values
    ('Q615', 'Q7156', 'Messi - Barcelona'),
    ('Q615', 'Q483020', 'Messi - PSG'),
    ('Q615', 'Q16844931', 'Messi - Inter Miami')
),
expected_relations(person_id, relative_id, relation, note) as (values
    ('Q483027', 'Q296350', 'father', 'Paolo Maldini - father Cesare'),
    ('Q296350', 'Q483027', 'child', 'Cesare Maldini - son Paolo'),
    ('Q171583', 'Q313674', 'sibling', 'Bobby Charlton - brother Jack'),
    ('Q313674', 'Q171583', 'sibling', 'Jack Charlton - brother Bobby')
),
expected_matches(competition_id, season, round, team1_id, team2_id, team1_score, team2_score, pen1, pen2, winner_side, note) as (values
    ('worldcup', '1966', 'Final', 'Q47762', 'Q43310', 4, 2, null, null, 1, '1966 final: England 4-2 West Germany aet'),
    ('worldcup', '2022', 'Final', 'Q79800', 'Q47774', 3, 3, 4, 2, 1, '2022 final: Argentina 3-3 France, 4-2 on penalties')
),
expected_goals(competition_id, season, round, scorer_id, goals, note) as (values
    ('worldcup', '1966', 'Final', 'Q212738', 3, '1966 final: Geoff Hurst hat-trick'),
    ('worldcup', '2022', 'Final', 'Q615', 2, '2022 final: Messi 2 goals'),
    ('worldcup', '2022', 'Final', 'Q21621995', 3, '2022 final: Mbappe hat-trick')
),
expected_standings(competition_id, season, position, team_id, points, note) as (values
    ('en.1', '2023-24', 1, 'Q50602', 91, 'Premier League 2023-24: Man City champions on 91')
),
expected_coaching(person_id, team_id, note) as (values
    ('Q164038', 'Q7156', 'Guardiola coached Barcelona'),
    ('Q164038', 'Q50602', 'Guardiola coached Man City')
),
expected_honours(competition_qid, end_year, winner_id, note) as (values
    ('Q18756', 2022, 'Q8682', 'Real Madrid won the 2021-22 Champions League'),
    ('Q9448', 2023, 'Q50602', 'Man City won the 2022-23 Premier League')
),
expected_person_honours(person_id, competition_qid, end_year, via, note) as (values
    ('Q615', 'Q18756', 2015, 'player', 'Messi won the 2014-15 Champions League with Barcelona'),
    ('Q164038', 'Q18756', 2023, 'coach', 'Guardiola won the 2022-23 Champions League as coach'),
    ('Q615', 'Q19317', 2022, 'player', 'Messi won the 2022 World Cup (from the final lineups)'),
    ('Q43666', 'Q82595', 2013, 'player', 'Thomas Muller won the 2012-13 Bundesliga (Wikidata names the club association)')
),
expected_honour_links(competition_qid, end_year, competition_id, season, note) as (values
    ('Q9448', 2024, 'en.1', '2023-24', 'Premier League 2023-24 links to the en.1 match data'),
    ('Q260858', 2021, 'euro', '2020', 'Euro 2020, played in 2021, links to the euro 2020 match data')
),
expected_awards(person_id, award_id, note) as (values
    ('Q615', 'Q166177', 'Messi won the Ballon d''Or')
),
expected_fame(person_id, min_percentile, note) as (values
    ('Q615', 0.99, 'Messi is in the most famous 1%'),
    ('Q11571', 0.99, 'Cristiano Ronaldo is in the most famous 1%')
),
expected_more_famous(person_id, than_id, note) as (values
    ('Q113704154', 'Q482931', 'Lamine Yamal is more famous lately than Ferenc Puskas, who has more Wikipedia articles'),
    ('Q615', 'Q12897', 'Messi is more famous lately than Pele')
)
select note from expected_spells e
where not exists (select 1 from {{ ref('fct_career_spell') }} s where s.person_id = e.person_id and s.team_id = e.team_id)
union all
select note from expected_relations e
where not exists (
    select 1 from {{ ref('fct_person_relation') }} r
    where r.person_id = e.person_id and r.relative_id = e.relative_id and r.relation = e.relation
)
union all
select note from expected_matches e
where not exists (
    select 1 from {{ ref('fct_match') }} m
    where (m.competition_id, m.season, m.round, m.team1_id, m.team2_id, m.team1_score, m.team2_score, m.winner_side)
        = (e.competition_id, e.season, e.round, e.team1_id, e.team2_id, e.team1_score, e.team2_score, e.winner_side)
      and m.pen1 is not distinct from e.pen1 and m.pen2 is not distinct from e.pen2
)
union all
select note from expected_goals e
where e.goals <> (
    select count(*) from {{ ref('fct_match_goal') }} g join {{ ref('fct_match') }} m using (match_id)
    where (m.competition_id, m.season, m.round, g.scorer_id) = (e.competition_id, e.season, e.round, e.scorer_id)
)
union all
select note from expected_standings e
where not exists (
    select 1 from {{ ref('fct_standing') }} s
    where (s.competition_id, s.season, s.position, s.team_id, s.points) = (e.competition_id, e.season, e.position, e.team_id, e.points)
)
union all
select note from expected_coaching e
where not exists (select 1 from {{ ref('fct_coach_spell') }} c where c.person_id = e.person_id and c.team_id = e.team_id)
union all
select note from expected_honours e
where not exists (
    select 1 from {{ ref('fct_honour') }} h
    where (h.competition_qid, h.end_year, h.winner_id) = (e.competition_qid, e.end_year, e.winner_id)
)
union all
select note from expected_person_honours e
where not exists (
    select 1 from {{ ref('fct_person_honour') }} h
    where (h.person_id, h.competition_qid, h.end_year, h.via) = (e.person_id, e.competition_qid, e.end_year, e.via)
)
union all
select note from expected_awards e
where not exists (select 1 from {{ ref('fct_person_award') }} a where a.person_id = e.person_id and a.award_id = e.award_id)
union all
select note from expected_fame e
where not exists (
    select 1 from {{ ref('dim_person') }} p where p.person_id = e.person_id and p.fame_percentile >= e.min_percentile
)
union all
select note from expected_more_famous e
where not exists (
    select 1 from {{ ref('dim_person') }} a join {{ ref('dim_person') }} b on b.person_id = e.than_id
    where a.person_id = e.person_id and a.fame_percentile > b.fame_percentile
)
union all
select note from expected_honour_links e
where not exists (
    select 1 from {{ ref('fct_honour') }} h
    where (h.competition_qid, h.end_year, h.competition_id, h.season) = (e.competition_qid, e.end_year, e.competition_id, e.season)
)
