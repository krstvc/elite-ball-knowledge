-- Views of a person's Wikipedia articles in every language, per month over the months in stg_wikimedia__pageviews.
-- pageviews_month_median is the fame signal: a single month's spike (news, or automated traffic the dump doesn't
-- flag; one player went from ~150 to 1.16M views in a month) moves the sum but not the median. A month without
-- views counts as 0.
-- shortcut: views of redirect titles are not counted, only the article's own title; add redirects if a well-known
-- name turns out to be mostly read through a redirect
with months as (
    select distinct month from {{ ref('stg_wikimedia__pageviews') }}
),

person_months as (
    select s.person_id, v.month, sum(v.views) as views
    from {{ ref('stg_wikidata__person_sitelink') }} s
    join {{ ref('stg_wikimedia__pageviews') }} v using (wiki, title)
    group by 1, 2
)

select
    p.person_id,
    sum(coalesce(pm.views, 0))::bigint as pageviews,
    quantile_disc(coalesce(pm.views, 0), 0.5)::bigint as pageviews_month_median,
    count(pm.month) as months_with_views
from (select distinct person_id from person_months) p
cross join months m
left join person_months pm on pm.person_id = p.person_id and pm.month = m.month
group by 1
