-- Puzzle pool: famous players (top 2%) with at least four senior clubs.
{{ ebk.career_path(person_filter=ebk.fame_between(0.98, 1, 'p') ~ ' and p.is_player', min_clubs=4) }}
