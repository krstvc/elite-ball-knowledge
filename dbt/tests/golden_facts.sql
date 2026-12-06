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
