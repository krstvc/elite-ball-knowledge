-- Family edges as stated on the football person's item.
select
    {{ qid('person') }} as person_id,
    {{ qid('relative') }} as relative_id,
    case property
        when 'P22' then 'father' when 'P25' then 'mother' when 'P40' then 'child'
        when 'P3373' then 'sibling' when 'P26' then 'spouse' else 'relative'
    end as relation,
    max(kinship_label) as relation_detail,
    min(coalesce(relative_label_en, relative_label_mul)) as relative_name,
    case min({{ qid('relative_gender') }}) when 'Q6581097' then 'male' when 'Q6581072' then 'female' else case when min(relative_gender) is not null then 'other' end end as relative_gender,
    max(cast(relative_sitelinks as int)) as relative_sitelinks
from ({{ latest_load('wikidata', 'person_relation') }})
-- humans on both sides: items like "grandfather" or a club are stated as relatives too
where relative_human is not null
  and {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }})
group by 1, 2, 3
having relative_id is not null
