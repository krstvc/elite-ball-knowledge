-- Long-tail trivia, one row per (person, fact_type, value). value_id = Wikidata item behind the value, if any
-- (birthplace -> place, other_sport -> sport, shirt_number -> team it was worn at).
select person_id, fact_type, value, value_id
from {{ ref('stg_wikidata__person_fact') }}
