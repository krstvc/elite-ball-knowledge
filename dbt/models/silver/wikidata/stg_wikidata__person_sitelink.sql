-- One row per football person x Wikipedia article, keyed as Wikimedia's page-view dumps write it:
-- https://en.wikipedia.org/ + 'Lionel Messi' -> en.wikipedia + Lionel_Messi
select distinct
    {{ qid('person') }} as person_id,
    replace(replace(wiki, 'https://', ''), '.org/', '') as wiki,
    replace(title, ' ', '_') as title
from ({{ latest_load('wikidata', 'person_sitelink') }})
