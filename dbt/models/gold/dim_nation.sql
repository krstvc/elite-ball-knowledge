select
    country_id as nation_id,
    coalesce(name, country_id) as name,
    iso2,
    dissolved_on
from {{ ref('stg_wikidata__country') }}
