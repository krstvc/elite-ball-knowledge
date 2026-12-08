-- Every Wikidata ID in gold is a QID. Catches IRIs that are not entities, like the .well-known/genid/... one
-- QLever gives an "unknown value" statement.
with ids as (
    select 'dim_person.person_id' as col, person_id as id from {{ ref('dim_person') }}
    union all select 'dim_person.nation_ids', unnest(nation_ids) from {{ ref('dim_person') }}
    union all select 'dim_team.team_id', team_id from {{ ref('dim_team') }}
    union all select 'dim_team.nation_id', nation_id from {{ ref('dim_team') }}
    union all select 'dim_nation.nation_id', nation_id from {{ ref('dim_nation') }}
    union all select 'fct_career_spell.team_id', team_id from {{ ref('fct_career_spell') }}
    union all select 'fct_coach_spell.team_id', team_id from {{ ref('fct_coach_spell') }}
    union all select 'fct_person_relation.relative_id', relative_id from {{ ref('fct_person_relation') }}
    union all select 'fct_person_fact.value_id', value_id from {{ ref('fct_person_fact') }}
    union all select 'fct_person_award.award_id', award_id from {{ ref('fct_person_award') }}
    union all select 'fct_honour.season_id', season_id from {{ ref('fct_honour') }}
    union all select 'fct_honour.competition_qid', competition_qid from {{ ref('fct_honour') }}
    union all select 'fct_honour.winner_id', winner_id from {{ ref('fct_honour') }}
)

select col, id from ids where id is not null and not regexp_full_match(id, 'Q\d+')
