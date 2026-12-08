-- Players' gender settles is_women when a team has enough of them: Wikidata's types and names miss many women's
-- teams and mislabel a few men's clubs.
with squad_gender as (
    select s.team_id, count(*) filter (where p.gender = 'female') as women, count(*) as players
    from {{ ref('stg_wikidata__career_spell') }} s
    join {{ ref('stg_wikidata__person') }} p using (person_id)
    where p.gender in ('male', 'female')
    group by 1
),

-- no English label: any label or alias in the other languages we fetch
alias_names as (
    select team_id, min(alias) as alias from {{ ref('stg_wikidata__team_alias') }} group by 1
)

select
    t.team_id,
    coalesce(t.name, a.alias, t.team_id) as name,
    t.team_type,
    t.is_reserve,
    case when g.players >= 10 then g.women > g.players / 2 else t.is_women end as is_women,
    t.country_id as nation_id,
    coalesce(t.sitelinks, 0) as fame_score
from {{ ref('stg_wikidata__team') }} t
left join squad_gender g using (team_id)
left join alias_names a using (team_id)
