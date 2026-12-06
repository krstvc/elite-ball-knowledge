select
    team_id,
    coalesce(name, team_id) as name,
    team_type,
    is_reserve,
    is_women,
    country_id as nation_id,
    coalesce(sitelinks, 0) as fame_score
from {{ ref('stg_wikidata__team') }}
