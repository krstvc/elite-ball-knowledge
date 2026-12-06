{# Deterministic pick of n rows for a day and game: every build that day, anywhere, picks the same rows,
   and each game_key gets a different pick. md5, not hash(): it is stable across DuckDB versions. #}
{% macro daily_pick(relation, id_column, game_key, day='current_date', n=1) %}
select * from {{ relation }}
order by md5(cast({{ day }} as varchar) || '|' || '{{ game_key }}' || '|' || cast({{ id_column }} as varchar))
limit {{ n }}
{% endmacro %}
