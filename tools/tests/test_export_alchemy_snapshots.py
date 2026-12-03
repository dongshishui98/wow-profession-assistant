import csv
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

from tools.export_alchemy_snapshots import (
    export_snapshots,
    main,
    parse_saved_variables,
    validate_database,
)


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

    def test_validate_database_accepts_only_the_four_targets(self):
        snapshots = validate_database(self.load_database("valid.lua"))

        self.assertEqual([3372, 3819, 4625, 250946], [snapshot.item_id for snapshot in snapshots])

    def test_validate_database_rejects_an_unknown_item(self):
        with self.assertRaisesRegex(ValueError, "unexpected item"):
            validate_database(self.load_database("unexpected_item.lua"))

    def test_invalid_fixtures_are_rejected(self):
        with self.assertRaises(ValueError):
            self.load_database("malformed.lua")
        with self.assertRaisesRegex(ValueError, "schema_version"):
            validate_database(self.load_database("wrong_schema.lua"))


class ExportSnapshotsTests(unittest.TestCase):
    fixtures_dir = Path(__file__).parent / "fixtures"

    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.output_dir = Path(self.temporary_directory.name)
        database = parse_saved_variables(
            (self.fixtures_dir / "valid.lua").read_text(encoding="utf-8")
        )
        self.snapshots = validate_database(database)
        self.imported_at = datetime(2024, 1, 2, 3, 4, 5, tzinfo=timezone.utc)

    def tearDown(self):
        self.temporary_directory.cleanup()

    def data_rows(self, path: Path):
        with path.open("r", encoding="utf-8", newline="") as handle:
            return list(csv.DictReader(handle))

    def test_export_writes_four_rows_to_latest_and_history(self):
        result = export_snapshots(
            self.snapshots,
            self.output_dir,
            "wow-infinite",
            "unknown",
            self.imported_at,
        )

        self.assertEqual(4, len(self.data_rows(result.latest_path)))
        self.assertEqual(4, len(self.data_rows(result.history_path)))
        self.assertEqual("3372", self.data_rows(result.latest_path)[0]["item_id"])

    def test_repeat_import_does_not_append_history(self):
        export_snapshots(
            self.snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
        )
        result = export_snapshots(
            self.snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
        )

        self.assertEqual(4, len(self.data_rows(result.history_path)))

    def test_new_snapshot_replaces_latest_and_appends_history(self):
        export_snapshots(
            self.snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
        )
        newer_database = parse_saved_variables(
            (self.fixtures_dir / "valid.lua")
            .read_text(encoding="utf-8")
            .replace("1700000000", "1700000100")
            .replace("12345", "9999")
            .replace("1700000001", "1700000101")
        )
        newer_snapshots = validate_database(newer_database)
        result = export_snapshots(
            newer_snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
        )

        self.assertEqual(4, len(self.data_rows(result.latest_path)))
        self.assertEqual("9999", self.data_rows(result.latest_path)[1]["unit_price_copper"])
        self.assertEqual(6, len(self.data_rows(result.history_path)))

    def test_invalid_existing_history_does_not_replace_latest(self):
        result = export_snapshots(
            self.snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
        )
        latest_before = result.latest_path.read_bytes()
        result.history_path.write_text("bad,header\n", encoding="utf-8")
        history_before = result.history_path.read_bytes()

        with self.assertRaisesRegex(ValueError, "history CSV header"):
            export_snapshots(
                self.snapshots, self.output_dir, "wow-infinite", "unknown", self.imported_at
            )

        self.assertEqual(latest_before, result.latest_path.read_bytes())
        self.assertEqual(history_before, result.history_path.read_bytes())


class CommandLineTests(unittest.TestCase):
    fixtures_dir = Path(__file__).parent / "fixtures"

    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.output_dir = Path(self.temporary_directory.name)

    def tearDown(self):
        self.temporary_directory.cleanup()

    def test_main_uses_default_client_and_market(self):
        exit_code = main(
            [
                "--source",
                str(self.fixtures_dir / "valid.lua"),
                "--output-dir",
                str(self.output_dir),
            ]
        )

        self.assertEqual(0, exit_code)
        with (self.output_dir / "alchemy_advisor_latest.csv").open(
            "r", encoding="utf-8", newline=""
        ) as handle:
            first_row = next(csv.DictReader(handle))
        self.assertEqual("wow-infinite", first_row["client"])
        self.assertEqual("unknown", first_row["market"])

    def test_main_does_not_create_output_for_bad_input(self):
        exit_code = main(
            [
                "--source",
                str(self.fixtures_dir / "wrong_schema.lua"),
                "--output-dir",
                str(self.output_dir),
            ]
        )

        self.assertEqual(2, exit_code)
        self.assertFalse((self.output_dir / "alchemy_advisor_latest.csv").exists())


if __name__ == "__main__":
    unittest.main()
