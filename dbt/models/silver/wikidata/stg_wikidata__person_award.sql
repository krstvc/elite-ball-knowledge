-- One row per person x award x year (year null when Wikidata gives none).
select distinct
    {{ qid('person') }} as person_id,
    {{ qid('award') }} as award_id,
    award_label as award_name,
    year({{ wd_date('point_in_time') }}) as award_year
from ({{ latest_load('wikidata', 'person_award') }})
where {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }}) and {{ qid('award') }} is not null
