import io
import json
import tarfile
import unittest

from openfootball import rows_from_tarball


def tarball(files: dict[str, object]) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for name, doc in files.items():
            data = json.dumps(doc).encode()
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
    return buf.getvalue()


class RowsFromTarball(unittest.TestCase):
    def test_keeps_only_match_files_one_row_per_match(self):
        data = tarball({
            "worldcup.json-master/1966/worldcup-full.json": {
                "name": "World Cup 1966",
                "matches": [{"team1": "England", "team2": "West Germany"}, {"team1": "Portugal", "team2": "USSR"}],
            },
            "worldcup.json-master/1966/worldcup.groups.json": {"name": "groups", "groups": []},
            "worldcup.json-master/README.md": "not json-matches",
        })
        rows = rows_from_tarball("worldcup.json", data)
        self.assertEqual([(r["path"], r["match_index"]) for r in rows], [("1966/worldcup-full.json", 0), ("1966/worldcup-full.json", 1)])
        self.assertEqual(json.loads(rows[0]["match_json"])["team2"], "West Germany")
        self.assertEqual(rows[0]["competition_name"], "World Cup 1966")


if __name__ == "__main__":
    unittest.main()
