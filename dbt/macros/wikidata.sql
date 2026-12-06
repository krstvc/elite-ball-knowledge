{# Wikidata entity IRI -> QID, e.g. http://www.wikidata.org/entity/Q615 -> Q615 #}
{% macro qid(col) -%}
  replace({{ col }}, 'http://www.wikidata.org/entity/', '')
{%- endmacro %}

{# Bronze keeps every load; silver reads only the newest snapshot. #}
{% macro latest_load(source_name, table_name) -%}
  select * from {{ source(source_name, table_name) }}
  where load_date = (select max(load_date) from {{ source(source_name, table_name) }})
{%- endmacro %}

{# Wikidata time literal -> date. Returns null for BCE / malformed values instead of failing. #}
{% macro wd_date(col) -%}
  try_cast(left({{ col }}, 10) as date)
{%- endmacro %}
