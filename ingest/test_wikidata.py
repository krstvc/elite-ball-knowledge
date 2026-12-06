import pathlib
import tempfile
import unittest

import duckdb

from wikidata import CSV_OPTS


class CsvDialect(unittest.TestCase):
    def test_comma_in_later_page_does_not_shift_columns(self):
        # Real CI failure: DuckDB sniffs "no quoting" from an unquoted first page, then splits
        # "Bojan Krkić, Sr." on a later page; the empty trailing column hides it from strict_mode.
        header = "person,label,label_mul,gender,sitelinks,kinship\n"
        with tempfile.TemporaryDirectory() as tmp:
            first = pathlib.Path(tmp, "0.csv")
            second = pathlib.Path(tmp, "1.csv")
            first.write_text(header + "".join(f"Q{i},Name {i},,http://x/Q6581097,{i},\n" for i in range(10)))
            second.write_text(header + 'Qx,"Bojan Krkić, Sr.",,http://x/Q6581097,3,\n')
            row = duckdb.connect().sql(
                f"select label, gender, sitelinks from read_csv({[str(first), str(second)]}, {CSV_OPTS}) "
                "where person = 'Qx'"
            ).fetchall()
        self.assertEqual(row, [("Bojan Krkić, Sr.", "http://x/Q6581097", "3")])


if __name__ == "__main__":
    unittest.main()
