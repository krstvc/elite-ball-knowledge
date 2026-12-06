-- One row per competition season x winner, as Wikidata records it: league titles, cups, and individual
-- prizes run as seasons (e.g. a yearly Ballon d'Or item). winner_kind says whether the winner is a known team or person.
select
    w.season_id,
    w.season_name,
    w.competition_id as competition_qid,
    w.competition_name,
    w.start_year,
    w.end_year,
    w.winner_id,
    coalesce(t.name, p.name, w.winner_name, w.winner_id) as winner_name,
    case when t.team_id is not null then 'team' when p.person_id is not null then 'person' else 'unknown' end as winner_kind
from {{ ref('stg_wikidata__season_winner') }} w
left join {{ ref('dim_team') }} t on t.team_id = w.winner_id
left join {{ ref('dim_person') }} p on p.person_id = w.winner_id
