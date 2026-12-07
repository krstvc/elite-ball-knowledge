select
    competition_id,
    name,
    kind,
    team_kind,
    tier,
    coalesce(string_split(nullif(nation_ids, ''), ' '), []) as nation_ids,
    standings = 'simple' as has_standings,
    wikidata_id as competition_qid
from {{ ref('competitions') }}
