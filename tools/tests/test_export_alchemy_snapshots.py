import unittest

from tools.export_alchemy_snapshots import parse_saved_variables


class ParseSavedVariablesTests(unittest.TestCase):
    def test_parse_saved_variables_reads_a_literal_table_only(self):
        parsed = parse_saved_variables(
            "AlchemyAdvisorDB = { schema_version = 1, snapshots = {} }"
        )

        self.assertEqual(1, parsed["schema_version"])
        self.assertEqual({}, parsed["snapshots"])


if __name__ == "__main__":
    unittest.main()
