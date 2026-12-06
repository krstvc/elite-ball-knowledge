-- Today's puzzle, as the JSON file the game's front end loads: guess the player from the clubs.
{{ config(materialized='external', location='output/todays_puzzle.json', format='json') }}
select current_date as puzzle_date, team_names as clubs, start_years, name as answer, person_id as answer_id
from ({{ ebk.daily_pick(ref('career_paths'), 'person_id', 'career_path') }})
