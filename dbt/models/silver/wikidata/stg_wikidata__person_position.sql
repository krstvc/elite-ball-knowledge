select distinct
    {{ qid('person') }} as person_id,
    {{ qid('position') }} as position_id,
    position_label as position_name
from ({{ latest_load('wikidata', 'person_position') }})
where {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }}) and {{ qid('position') }} is not null
