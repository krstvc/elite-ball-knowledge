-- Source team name (per competition) -> Wikidata team. A hand override wins. Otherwise a normalized match on the
-- team's label or any of its names (8 languages). Ranked by: the name as written over the suffix-stripped one
-- ("Botafogo SP" is not Botafogo RJ); a team players actually play for (at least 10% of the busiest candidate's
-- career spells: drops cities, parent sports clubs and tiny namesakes); the exact label ("Paris FC" over PSG);
-- label over alias; more spells. Domestic competitions only match teams from their countries, international club
-- competitions from the "(ARG)" code's country; club competitions only clubs, national ones only men's national teams.
with source_names as (
    select
        competition_id,
        team_name,
        -- international club competitions append the country ("Arsenal FC (ENG)"), Brazilian leagues the state ("Flamengo RJ")
        regexp_replace(team_name, '(\s*\([A-Z]{3}\)| [A-Z]{2})+$', '') as clean_name,
        nullif(regexp_extract(team_name, '\(([A-Z]{3})\)$', 1), '') as fifa_code,
        -- slots in not-yet-played fixtures: "A1", "Runner-up Group B", "Winner Match 49", "N.N.", "Sieger EF"
        regexp_matches(team_name, '^([A-L][1-4]$|[123](st|nd|rd) Group|Winner|Runner-up|Loser|[WL]\d|N\.N\.$|Sieger )') as is_placeholder
    from (
        select competition_id, team1_name as team_name from {{ ref('stg_openfootball__match') }}
        union
        select competition_id, team2_name from {{ ref('stg_openfootball__match') }}
    )
),

team_spells as (
    select team_id, count(*) as spells from {{ ref('stg_wikidata__career_spell') }} group by 1
),

team_names as (
    select team_id, {{ norm_team('name') }} as name_norm, 1 as name_rank from {{ ref('stg_wikidata__team') }} where name is not null
    union all
    select team_id, {{ norm_team('alias') }}, 2 from {{ ref('stg_wikidata__team_alias') }}
),

candidates as (
    select s.competition_id, s.team_name, t.team_id, min(n.name_rank) as name_rank, max(ts.spells) as spells,
           min(case when n.name_norm = {{ norm_team('s.team_name') }} then 0 else 1 end) as stripped,
           bool_or({{ norm_name('t.name') }} = {{ norm_name("regexp_replace(s.team_name, '\\s*\\([A-Z]{3}\\)$', '')") }}) as exact
    from source_names s
    join {{ ref('competitions') }} c using (competition_id)
    left join {{ ref('fifa_codes') }} f using (fifa_code)
    join team_names n on n.name_norm in ({{ norm_team('s.team_name') }}, {{ norm_team('s.clean_name') }})
    join {{ ref('stg_wikidata__team') }} t on t.team_id = n.team_id
    join team_spells ts on ts.team_id = t.team_id
    where not t.is_women
      and t.team_type = case c.team_kind when 'national' then 'national' else 'club' end
      and (c.nation_ids is null or t.country_id is null or list_contains(string_split(c.nation_ids, ' '), t.country_id))
      and (f.nation_ids is null or t.country_id is null or list_contains(string_split(f.nation_ids, ' '), t.country_id))
    group by 1, 2, 3
),

viable as (
    select *, spells >= 0.1 * max(spells) over (partition by competition_id, team_name, stripped) as is_viable
    from candidates
),

chosen as (
    select *, count(*) over (partition by competition_id, team_name) as n_candidates
    from viable
    qualify row_number() over (
        partition by competition_id, team_name
        order by stripped, is_viable desc, exact desc, name_rank, spells desc, team_id
    ) = 1
),

overrides as (
    -- only to teams we have: a small sample (CI fixtures) lacks many, and those names fall back to the matching
    select s.competition_id, s.team_name, o.team_id
    from source_names s
    join {{ ref('team_name_overrides') }} o
      on o.source_name in (s.team_name, s.clean_name) and o.competition_id in (s.competition_id, '*')
    join {{ ref('stg_wikidata__team') }} t on t.team_id = o.team_id
    qualify row_number() over (partition by s.competition_id, s.team_name order by o.competition_id = '*', o.source_name <> s.team_name) = 1
)

select
    s.competition_id,
    s.team_name,
    coalesce(o.team_id, b.team_id) as team_id,
    case
        when o.team_id is not null then 'override'
        when b.name_rank = 1 then 'label'
        when b.name_rank = 2 then 'alias'
        when s.is_placeholder then 'placeholder'
        else 'unresolved'
    end as match_method,
    coalesce(b.n_candidates, 0) as n_candidates
from source_names s
left join chosen b using (competition_id, team_name)
left join overrides o using (competition_id, team_name)
where s.team_name is not null
