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
)
select note from expected_spells e
where not exists (select 1 from {{ ref('fct_career_spell') }} s where s.person_id = e.person_id and s.team_id = e.team_id)
union all
select note from expected_relations e
where not exists (
    select 1 from {{ ref('fct_person_relation') }} r
    where r.person_id = e.person_id and r.relative_id = e.relative_id and r.relation = e.relation
)
