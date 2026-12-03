import unittest
from pathlib import Path

from tools.export_alchemy_snapshots import parse_saved_variables, validate_database


class ParseSavedVariablesTests(unittest.TestCase):
    def test_parse_saved_variables_reads_a_literal_table_only(self):
        parsed = parse_saved_variables(
            "AlchemyAdvisorDB = { schema_version = 1, snapshots = {} }"
        )

        self.assertEqual(1, parsed["schema_version"])
        self.assertEqual({}, parsed["snapshots"])


class ValidateDatabaseTests(unittest.TestCase):
    fixtures_dir = Path(__file__).parent / "fixtures"

    def load_database(self, name: str):
        return parse_saved_variables((self.fixtures_dir / name).read_text(encoding="utf-8"))

    def test_validate_database_accepts_only_the_two_targets(self):
        snapshots = validate_database(self.load_database("valid.lua"))

        self.assertEqual([3819, 250946], [snapshot.item_id for snapshot in snapshots])

    def test_validate_database_rejects_an_unknown_item(self):
        with self.assertRaisesRegex(ValueError, "unexpected item"):
            validate_database(self.load_database("unexpected_item.lua"))

    def test_invalid_fixtures_are_rejected(self):
        with self.assertRaises(ValueError):
            self.load_database("malformed.lua")
        with self.assertRaisesRegex(ValueError, "schema_version"):
            validate_database(self.load_database("wrong_schema.lua"))


if __name__ == "__main__":
    unittest.main()
