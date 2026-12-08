-- One row per P54 "member of sports team" statement.
select
    replace(statement, 'http://www.wikidata.org/entity/statement/', '') as spell_id,
    min({{ qid('person') }}) as person_id,
    min({{ qid('team') }}) as team_id,
    min({{ wd_date('start_date') }}) as start_date,
    max(cast(start_precision as int)) as start_precision,
    max({{ wd_date('end_date') }}) as end_date,
    max(cast(end_precision as int)) as end_precision,
    max(cast(try_cast(appearances as double) as int)) as appearances,
    max(cast(try_cast(goals as double) as int)) as goals,
    coalesce(bool_or({{ qid('acquisition') }} = 'Q2914547'), false) as is_loan
from ({{ latest_load('wikidata', 'career_spell') }})
where {{ qid('person') }} in (select person_id from {{ ref('stg_wikidata__person') }}) and {{ qid('team') }} is not null
group by 1
