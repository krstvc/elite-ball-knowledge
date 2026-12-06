select distinct
    {{ qid('person') }} as person_id,
    fact_type,
    coalesce(value, value_label) as value,
    {{ qid('value_item') }} as value_id
from ({{ latest_load('wikidata', 'person_fact') }})
where coalesce(value, value_label, value_item) is not null
