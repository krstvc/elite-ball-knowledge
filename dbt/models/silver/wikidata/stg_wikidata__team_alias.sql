select distinct
    {{ qid('team') }} as team_id,
    alias
from ({{ latest_load('wikidata', 'team_alias') }})
where alias is not null and {{ qid('team') }} is not null
