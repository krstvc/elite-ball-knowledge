select distinct
    {{ qid('person') }} as person_id,
    {{ qid('country') }} as country_id,
    case property when 'P1532' then 'sport' else 'citizenship' end as kind
from ({{ latest_load('wikidata', 'person_country') }})
