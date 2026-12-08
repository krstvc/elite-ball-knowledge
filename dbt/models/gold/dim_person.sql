-- Every person the knowledge base knows: football people, plus their relatives (who may never have played).
with football as (
    select * from {{ ref('stg_wikidata__person') }}
),

-- nationality = "country for sport" when stated, else citizenship
nations as (
    select person_id, list(distinct country_id order by country_id) as nation_ids
    from (
        select *, bool_or(kind = 'sport') over (partition by person_id) as has_sport
        from {{ ref('stg_wikidata__person_country') }}
    )
    where kind = 'sport' or not has_sport
    group by 1
),

positions as (
    select person_id, list(distinct position_name order by position_name) as positions
    from {{ ref('stg_wikidata__person_position') }}
    where position_name is not null
    group by 1
),

-- no English label: the person's Wikipedia article title, English first, without its "(footballer)" suffix
article_names as (
    select person_id, arg_min(regexp_replace(replace(title, '_', ' '), ' \([^)]*\)$', ''), (wiki <> 'en.wikipedia', wiki)) as article_name
    from {{ ref('stg_wikidata__person_sitelink') }}
    group by 1
),

relatives_only as (
    select relative_id as person_id, min(relative_name) as name, min(relative_gender) as gender, max(relative_sitelinks) as sitelinks
    from {{ ref('stg_wikidata__person_relation') }}
    where relative_id not in (select person_id from football)
    group by 1
),

people as (
    select person_id, name, description, gender, birth_date, birth_precision, death_date, sitelinks,
           is_player, is_manager, true as is_football_person
    from football
    union all
    select person_id, name, null, gender, null, null, null, sitelinks,
           false, false, false
    from relatives_only
)

select
    p.person_id,
    coalesce(p.name, a.article_name, p.person_id) as name,
    p.description,
    p.gender,
    p.birth_date,
    year(p.birth_date) as birth_year,
    p.birth_precision,
    p.death_date,
    p.is_player,
    p.is_manager,
    p.is_football_person,
    coalesce(n.nation_ids, []) as nation_ids,
    coalesce(pos.positions, []) as positions,
    coalesce(p.sitelinks, 0) as fame_score,
    coalesce(v.pageviews, 0) as pageviews_12m,
    coalesce(v.pageviews_month_median, 0) as pageviews_month_median,
    -- how famous lately: a typical month's Wikipedia views; the article count orders the many people with
    -- (almost) none
    case when p.is_football_person
        then percent_rank() over (
            partition by p.is_football_person
            order by coalesce(v.pageviews_month_median, 0), coalesce(v.pageviews, 0), coalesce(p.sitelinks, 0)
        )
    end as fame_percentile
from people p
left join nations n using (person_id)
left join positions pos using (person_id)
left join article_names a using (person_id)
left join {{ ref('int_person_pageviews') }} v using (person_id)
