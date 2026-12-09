{# Name normalization for matching names across sources. Applied identically to both sides of a match. #}

{# Full stops dropped (F.C. = FC), letters/digits only, lower case, no accents, German umlaut spellings folded (Hoettges = Höttges), single spaces.
   Letters strip_accents leaves alone are spelled out first, or the letter filter would delete them (Solskjær = SOLSKJAER). #}
{% macro norm_name(col) -%}
  trim(regexp_replace(
    replace(replace(replace(
      regexp_replace(strip_accents(
        replace(replace(replace(replace(translate(lower(replace({{ col }}, '.', '')), 'øłđðı', 'olddi'), 'ß', 'ss'), 'æ', 'ae'), 'œ', 'oe'), 'þ', 'th')
      ), '[^a-z0-9]+', ' ', 'g'),
    'oe', 'o'), 'ue', 'u'), 'ae', 'a'),
  '\s+', ' ', 'g'))
{%- endmacro %}

{# Team name without club-form and "national team" filler words or founding years:
   "Real Madrid Club de Fútbol" -> "real madrid", "France national football team" -> "france",
   "FC St. Pauli 1910" -> "st pauli". #}
{% macro norm_team(col) -%}
  trim(regexp_replace(
    regexp_replace(
      {# doubled spaces give every word its own delimiters, so adjacent filler words all match (RE2 has no lookahead) #}
      ' ' || replace({{ norm_name(col) }}, ' ', '  ') || ' ',
      ' (fc|afc|cf|sc|ac|as|ss|us|ssc|cd|sd|ud|rcd|rc|ca|cp|fk|sk|nk|bk|if|sv|vfl|vfb|tsg|ogc|aj|club|de|del|futbol|football|calcio|association|national|team|men|mens|s|the|and|uc|(18|19|20)[0-9][0-9]) ',
      ' ', 'g'),
  '\s+', ' ', 'g'))
{%- endmacro %}
