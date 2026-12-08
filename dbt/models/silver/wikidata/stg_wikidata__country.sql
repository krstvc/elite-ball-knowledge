select
    {{ qid('country') }} as country_id,
    min(coalesce(label_en, label_mul)) as name,
    min(iso2) as iso2,
    min({{ wd_date('dissolved') }}) as dissolved_on
from ({{ latest_load('wikidata', 'country') }})
where {{ qid('country') }} is not null
group by 1
