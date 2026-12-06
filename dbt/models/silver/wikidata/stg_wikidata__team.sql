-- One row per team. Type comes from its "instance of" labels, plus the team name for youth sides
-- (many U-20/U-23 teams are typed only as "national association football team") and reserve sides.
-- shortcut: label-based classification; replace with a seed of P31 QIDs if misclassification shows up.
with teams as (
    select
        {{ qid('team') }} as team_id,
        min(coalesce(label_en, label_mul)) as name,
        coalesce(bool_or(instance_of_label ilike '%national%team%'), false) as is_national,
        coalesce(bool_or(instance_of_label ilike '%under-%' or instance_of_label ilike '%youth%' or instance_of_label ilike '%olympic%'), false) as is_youth_typed,
        coalesce(bool_or(instance_of_label in ('reserve team', 'farm team', 'association football academy', 'youth system')
            or instance_of_label ilike 'under-%'), false) as is_reserve,
        coalesce(bool_or(instance_of_label ilike 'women%'), false) as is_women,
        min({{ qid('country') }}) as country_id,
        max(cast(sitelinks as int)) as sitelinks
    from ({{ latest_load('wikidata', 'team') }})
    group by 1
)

select
    team_id,
    name,
    case
        when is_national and (is_youth_typed or regexp_matches(name, '(?i)under-\d|\bU-?\d{2}\b|youth|olympic')) then 'national_youth'
        when is_national then 'national'
        else 'club'
    end as team_type,
    -- reserve and youth sides often lack those types: "Borussia Dortmund II" is one when "Borussia Dortmund" is a
    -- team too ("Willem II" is not, there is no "Willem"); "Chelsea F.C. Reserves and Academy", "Real Madrid Juvenil A"
    is_reserve
        or coalesce(regexp_matches(name, ' (II|III|B|C)$')
            and regexp_replace(name, ' (II|III|B|C)$', '') in (select name from teams where name is not null), false)
        or coalesce(not is_national and regexp_matches(name, '(?i)\b(reserves|youth|juvenil|primavera|development squad)\b|\bU-?\d{2}\b'), false)
        as is_reserve,
    is_women,
    country_id,
    sitelinks
from teams
