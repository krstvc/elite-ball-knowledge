{# One row per person: their senior club career in order (reserve teams and, by default, loans left out).
   person_filter is a SQL predicate on dim_person, aliased p: career_path(ebk.fame_between(0.9, 1, 'p')).
   By default only people whose every senior club spell has a start date: an undated spell has no place in the order. #}
{% macro career_path(person_filter='true', min_clubs=1, include_loans=false, include_undated=false) %}
select
    p.person_id,
    p.name,
    p.fame_percentile,
    list(t.team_id order by s.career_order) as team_ids,
    list(t.name order by s.career_order) as team_names,
    list(s.start_year order by s.career_order) as start_years
from {{ source('ebk', 'fct_career_spell') }} s
join {{ source('ebk', 'dim_person') }} p using (person_id)
join {{ source('ebk', 'dim_team') }} t using (team_id)
where t.team_type = 'club' and not t.is_reserve
  {% if not include_loans %}and not s.is_loan{% endif %}
  and ({{ person_filter }})
group by p.person_id, p.name, p.fame_percentile
having count(*) >= {{ min_clubs }}
  {% if not include_undated %}and count(s.start_year) = count(*){% endif %}
{% endmacro %}
