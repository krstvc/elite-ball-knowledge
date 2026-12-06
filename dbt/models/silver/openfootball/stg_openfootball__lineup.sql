-- One row per player named in a lineup: starters and bench. "lineup" is a list of two sides.
with sides as (
    select match_id, unnest(json_extract(j, '$.lineup[*]')) as side, generate_subscripts(json_extract(j, '$.lineup[*]'), 1)::int as team_side
    from {{ ref('stg_openfootball__match') }}
),

players as (
    select match_id, team_side, 'starter' as role, unnest(json_extract(side, '$.starter[*]')) as p from sides
    union all
    select match_id, team_side, 'bench', unnest(json_extract(side, '$.bench[*]')) from sides
)

select distinct
    match_id,
    team_side,
    role,
    p ->> '$.name' as player_name,
    coalesce(try_cast(p ->> '$.captain' as boolean), false) as is_captain
from players
where p ->> '$.name' is not null
