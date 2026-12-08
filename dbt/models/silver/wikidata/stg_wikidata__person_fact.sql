select distinct
    {{ qid('person') }} as person_id,
    fact_type,
    coalesce(value, value_label) as value,
    {{ qid('value_item') }} as value_id
from ({{ latest_load('wikidata', 'person_fact') }})
where coalesce(value, value_label, {{ qid('value_item') }}) is not null
  and {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }})
