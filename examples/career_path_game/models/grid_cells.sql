-- Every grid cell with at least 3 valid answers.
{{ ebk.grid_cells(ref('grid_attributes'), min_answers=3) }}
