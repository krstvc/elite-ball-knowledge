{# Valid cells for a grid game ("played for X and Y", "Brazilian who won La Liga"): pairs of attributes at
   least min_answers people share. attributes is a relation with one row per person and attribute:
   person_id, attr_id, attr_name. Each pair comes once (row_attr_id < col_attr_id). #}
{% macro grid_cells(attributes, min_answers=1) %}
select
    a.attr_id as row_attr_id,
    min(a.attr_name) as row_attr_name,
    b.attr_id as col_attr_id,
    min(b.attr_name) as col_attr_name,
    count(distinct a.person_id) as n_answers,
    list(distinct a.person_id order by a.person_id) as answer_ids
from {{ attributes }} a
join {{ attributes }} b on a.person_id = b.person_id and a.attr_id < b.attr_id
group by a.attr_id, b.attr_id
having count(distinct a.person_id) >= {{ min_answers }}
{% endmacro %}
