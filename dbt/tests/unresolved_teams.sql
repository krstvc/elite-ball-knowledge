-- Source team names not matched to a Wikidata team. Fix by adding a row to seeds/team_name_overrides.csv.
{{ config(severity = 'warn') }}
select competition_id, team_name, n_candidates
from {{ ref('int_team_resolution') }}
where match_method = 'unresolved'
