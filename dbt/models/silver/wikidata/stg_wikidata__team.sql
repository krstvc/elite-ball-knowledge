-- One row per team. Type comes from its sport, then its "instance of" labels, plus the team name for youth sides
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
        -- a team's sport, when stated: rugby, cricket or handball national teams are "national teams" too.
        -- Football: association football, men's / women's association football, or typed as a football team.
        coalesce(bool_or({{ qid('sport') }} in ('Q2736', 'Q31930761', 'Q606060')
            or instance_of_label ilike '%association football%'), false) as is_football,
        coalesce(bool_or({{ qid('sport') }} in ('Q171401', 'Q59489076')), false) as is_futsal,
        coalesce(bool_or({{ qid('sport') }} = 'Q210778'), false) as is_beach_soccer,
        count({{ qid('sport') }}) > 0 as has_sport,
        coalesce(bool_or(instance_of_label ilike '%multi-sport%' or instance_of_label ilike '%sports club%' or instance_of_label ilike '%sports society%'), false) as is_multi_sport,
        list(distinct {{ qid('parent') }}) filter (where {{ qid('parent') }} is not null) as parent_ids,
        min({{ qid('country') }}) as country_id,
        max(cast(sitelinks as int)) as sitelinks
    from ({{ latest_load('wikidata', 'team') }})
    where {{ qid('team') }} is not null
    group by 1
)

select
    team_id,
    name,
    case
        -- multi-sport clubs list their other sports, and careers are often recorded on the club itself
        when has_sport and not is_football and not is_multi_sport then case when is_futsal then 'futsal' when is_beach_soccer then 'beach_soccer' else 'other_sport' end
        when is_national and (is_youth_typed or regexp_matches(name, '(?i)under-\d|\bU-?\d{2}\b|youth|olympic')) then 'national_youth'
        when is_national then 'national'
        else 'club'
    end as team_type,
    -- reserve and youth sides often lack those types: "Borussia Dortmund II" is one when "Borussia Dortmund" is a
    -- team too ("Willem II" is not, there is no "Willem"); "Chelsea F.C. Reserves and Academy", "Real Madrid Juvenil A"
    is_reserve
        -- a parent club (P831) whose name the team extends: "Juventus Next Gen" of Juventus. P831 also points first
        -- teams at their club association of the same name, and affiliates at a foreign partner (Cape Town Spurs at Ajax)
        or exists (
            select 1 from teams p
            where list_contains(t.parent_ids, p.team_id) and p.is_football and not p.is_multi_sport
              and starts_with({{ norm_team('t.name') }}, {{ norm_team('p.name') }})
              and {{ norm_team('t.name') }} <> {{ norm_team('p.name') }}
              -- a women's section names its club as parent too
              and not t.is_women and not regexp_matches(t.name, '(?i)\bwomen|\bladies\b|\bfemenin|\bfeminin|\bfrauen|\bdamen\b')
        )
        or coalesce(regexp_matches(name, ' (II|III|B|C)$')
            and regexp_replace(name, ' (II|III|B|C)$', '') in (select name from teams where name is not null), false)
        or coalesce(not is_national and regexp_matches(name, '(?i)\b(reserves|youth|juvenil|primavera|development squad)\b|\bU-?\d{2}\b'), false)
        as is_reserve,
    is_women or coalesce(regexp_matches(name, '(?i)\bwomen|\bladies\b|\bfemenin|\bfeminin|\bfrauen|\bdamen\b'), false) as is_women,
    country_id,
    sitelinks
from teams t
