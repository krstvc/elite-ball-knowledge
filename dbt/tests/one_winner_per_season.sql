{{ config(severity = 'warn') }}
-- Contested titles (fct_honour.is_contested): a competition that almost always has one winner lists another for
-- the same edition. Usually a mistake on the season item (Euro 2004 lists Portugal, the runner-up, next to Greece;
-- the 2014–15 Segunda División is filed under La Liga); fix on Wikidata.
select competition_qid, season_id, season_name, winner_name
from {{ ref('fct_honour') }}
where is_contested
