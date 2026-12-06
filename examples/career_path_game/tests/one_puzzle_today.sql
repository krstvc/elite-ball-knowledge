-- The game needs exactly one puzzle for today.
select count(*) as puzzles from {{ ref('todays_puzzle') }} having count(*) <> 1
