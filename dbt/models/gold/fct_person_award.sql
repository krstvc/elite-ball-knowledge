-- Awards a football person received (P166): player of the year awards, halls of fame, state orders.
select person_id, award_id, coalesce(award_name, award_id) as award_name, award_year
from {{ ref('stg_wikidata__person_award') }}
