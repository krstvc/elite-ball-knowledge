-- Family edges in both directions: (person, relative, what the relative is to the person).
-- "sons of X": person_id = X and relation = 'child'. "father of X": person_id = X and relation = 'father'.
with stated as (
    select * from {{ ref('stg_wikidata__person_relation') }}
),

reversed as (
    select
        r.relative_id as person_id,
        r.person_id as relative_id,
        case r.relation
            when 'father' then 'child'
            when 'mother' then 'child'
            when 'child' then case p.gender when 'male' then 'father' when 'female' then 'mother' else 'parent' end
            else r.relation
        end as relation,
        -- kinship detail (e.g. "nephew") is not invertible without a lookup; keep it only on the stated side
        case when r.relation in ('sibling', 'spouse') then r.relation_detail end as relation_detail
    from stated r
    left join {{ ref('dim_person') }} p on p.person_id = r.person_id
)

select person_id, relative_id, relation, max(relation_detail) as relation_detail
from (
    select person_id, relative_id, relation, relation_detail from stated
    union all
    select * from reversed
)
group by 1, 2, 3
