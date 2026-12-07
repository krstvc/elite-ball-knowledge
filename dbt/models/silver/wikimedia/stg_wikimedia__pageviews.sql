-- Monthly views per Wikipedia article over the 12 newest months landed (fewer while the first year fills in).
with months as (
    select distinct month from {{ source('wikimedia', 'pageviews') }} order by month desc limit 12
)

select wiki, title, month, views
from {{ source('wikimedia', 'pageviews') }}
where month in (select month from months)
