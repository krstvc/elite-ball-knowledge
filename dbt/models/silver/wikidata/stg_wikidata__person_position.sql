select distinct
    {{ qid('person') }} as person_id,
    {{ qid('position') }} as position_id,
    position_label as position_name
from ({{ latest_load('wikidata', 'person_position') }})
