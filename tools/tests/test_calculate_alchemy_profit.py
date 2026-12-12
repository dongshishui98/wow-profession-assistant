import csv
import io
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path

from decimal import Decimal

from tools.calculate_alchemy_profit import calculate_profit, calculate_latest_file, main


def latest_rows(winter, fire, vial, potion):
    return [
        {"item_id": "3819", "status": "ok", "unit_price_copper": str(winter)},
        {"item_id": "4625", "status": "ok", "unit_price_copper": str(fire)},
        {"item_id": "3372", "status": "ok", "unit_price_copper": str(vial)},
        {"item_id": "250946", "status": "ok", "unit_price_copper": str(potion)},
    ]


class CalculateProfitTests(unittest.TestCase):
    def test_calculate_profit_uses_recipe_cost_and_default_fee(self):
        result = calculate_profit(latest_rows(winter=100, fire=200, vial=10, potion=1000))

        self.assertEqual("ok", result.status)
        self.assertEqual(610, result.material_cost_copper)
        self.assertEqual(50, result.auction_fee_copper)
        self.assertEqual(950, result.net_revenue_copper)
        self.assertEqual(340, result.net_profit_copper)

    def test_calculate_profit_accepts_a_custom_fee_rate(self):
        result = calculate_profit(
            latest_rows(winter=100, fire=200, vial=10, potion=1000), Decimal("0.10")
        )

        self.assertEqual(100, result.auction_fee_copper)
        self.assertEqual(290, result.net_profit_copper)

    def test_calculate_profit_marks_missing_or_non_ok_price(self):
        rows = latest_rows(winter=100, fire=200, vial=10, potion=1000)
        rows[1]["status"] = "empty"
        rows[1]["unit_price_copper"] = ""

        result = calculate_profit(rows)

        self.assertEqual("missing_price", result.status)
        self.assertIsNone(result.net_profit_copper)

    def test_calculate_latest_file_writes_one_profit_row(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            directory = Path(temporary_directory)
            input_path = directory / "alchemy_advisor_latest.csv"
            with input_path.open("w", encoding="utf-8", newline="") as handle:
                writer = csv.DictWriter(handle, fieldnames=("item_id", "status", "unit_price_copper"))
                writer.writeheader()
                writer.writerows(latest_rows(100, 200, 10, 1000))

            output_path = calculate_latest_file(directory)

            with output_path.open("r", encoding="utf-8", newline="") as handle:
                rows = list(csv.DictReader(handle))
            self.assertEqual(1, len(rows))
            self.assertEqual("ok", rows[0]["status"])
            self.assertEqual("340", rows[0]["net_profit_copper"])
            self.assertEqual("100", rows[0]["winter_price_copper"])
            self.assertEqual("200", rows[0]["firebloom_price_copper"])
            self.assertEqual("10", rows[0]["leaded_vial_price_copper"])
            self.assertEqual("1000", rows[0]["potion_price_copper"])
            self.assertEqual("0.05", rows[0]["fee_rate"])
            self.assertEqual("0.557377", rows[0]["profit_margin"])

    def test_main_rejects_an_invalid_fee_rate_without_writing_output(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            directory = Path(temporary_directory)
            stderr = io.StringIO()

            with redirect_stderr(stderr):
                exit_code = main(["--input-dir", str(directory), "--fee-rate", "1"])

            self.assertEqual(2, exit_code)
            self.assertIn("fee rate", stderr.getvalue())
            self.assertFalse((directory / "alchemy_profit_latest.csv").exists())


if __name__ == "__main__":
    unittest.main()
