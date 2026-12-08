{{ config(severity = 'warn') }}
-- League champions per Wikidata that differ from the top of the table computed from openfootball results.
-- Usually a Wikidata mistake (a play-off or lower-league winner on the wrong season item) or a season the
-- match data does not have complete; lists them for a look rather than failing the build.
select h.competition_id, h.season, h.winner_name as wikidata_champion, t.name as top_of_table
from {{ ref('fct_honour') }} h
join {{ ref('fct_standing') }} s on s.competition_id = h.competition_id and s.season = h.season and s.position = 1
left join {{ ref('dim_team') }} t on t.team_id = s.team_id
where h.winner_kind = 'team' and s.is_final and s.team_id is distinct from h.team_id
