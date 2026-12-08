-- One row per football person (player and/or manager). Humans only: Wikidata gives fictional players (Captain
-- Tsubasa, video-game characters) the footballer occupation too.
select
    {{ qid('person') }} as person_id,
    min(coalesce(label_en, label_mul)) as name,
    min(description) as description,
    case min({{ qid('gender') }}) when 'Q6581097' then 'male' when 'Q6581072' then 'female' else case when min(gender) is not null then 'other' end end as gender,
    -- several birth dates on one item: keep the most precise
    arg_max({{ wd_date('birth_date') }}, cast(birth_precision as int)) as birth_date,
    max(cast(birth_precision as int)) as birth_precision,
    min({{ wd_date('death_date') }}) as death_date,
    max(cast(sitelinks as int)) as sitelinks,
    bool_or(occupation like '%/Q937857') as is_player,
    bool_or(occupation like '%/Q628099') as is_manager
from ({{ latest_load('wikidata', 'person') }})
group by 1
having bool_or(human is not null)
