{# Difficulty filter on dim_person: fame percentile between lo and hi (0 = most obscure, 1 = most famous).
   Pass the table alias when the query joins several tables: fame_between(0.9, 1, 'p'). #}
{% macro fame_between(lo, hi, alias=none) -%}
{{ alias ~ '.' if alias }}fame_percentile between {{ lo }} and {{ hi }}
{%- endmacro %}
