-- One row per goal. team_side = the side credited with the goal (an own goal is listed under the side it counts for).
with goals as (
    select match_id, 1 as team_side, unnest(json_extract(j, '$.goals1[*]')) as g, generate_subscripts(json_extract(j, '$.goals1[*]'), 1) as goal_index
    from {{ ref('stg_openfootball__match') }}
    union all
    select match_id, 2, unnest(json_extract(j, '$.goals2[*]')), generate_subscripts(json_extract(j, '$.goals2[*]'), 1)
    from {{ ref('stg_openfootball__match') }}
)

select
    md5(concat_ws('|', match_id, team_side, goal_index)) as goal_id,
    match_id,
    team_side,
    goal_index,
    g ->> '$.name' as scorer_name,
    g ->> '$.minute' as minute,
    try_cast(regexp_extract(g ->> '$.minute', '^(\d+)', 1) as int) as minute_int,
    try_cast(nullif(regexp_extract(g ->> '$.minute', '\+(\d+)', 1), '') as int) as stoppage_minute,
    coalesce(try_cast(g ->> '$.penalty' as boolean), false) as is_penalty,
    coalesce(try_cast(g ->> '$.owngoal' as boolean), false) as is_own_goal
from goals
