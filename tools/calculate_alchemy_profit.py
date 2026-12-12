"""Calculate the current repair-potion profit from latest market rows."""

import csv
import os
import argparse
import sys
import tempfile
from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path


RECIPE = {3819: 2, 4625: 2, 3372: 1}
PRODUCT_ID = 250946
DEFAULT_FEE_RATE = Decimal("0.05")
OUTPUT_COLUMNS = (
    "status",
    "winter_price_copper",
    "firebloom_price_copper",
    "leaded_vial_price_copper",
    "potion_price_copper",
    "fee_rate",
    "material_cost_copper",
    "auction_fee_copper",
    "net_revenue_copper",
    "net_profit_copper",
    "profit_margin",
)


@dataclass(frozen=True)
class ProfitResult:
    status: str
    material_cost_copper: int | None
    auction_fee_copper: int | None
    net_revenue_copper: int | None
    net_profit_copper: int | None
    profit_margin: Decimal | None


def valid_prices(rows):
    prices = {}
    for row in rows:
        if row.get("status") != "ok":
            continue
        try:
            item_id = int(row["item_id"])
            price = int(row["unit_price_copper"])
        except (KeyError, TypeError, ValueError):
            continue
        if price > 0:
            prices[item_id] = price
    return prices


def calculate_profit(rows, fee_rate=DEFAULT_FEE_RATE):
    prices = valid_prices(rows)

    required_ids = set(RECIPE) | {PRODUCT_ID}
    if not required_ids.issubset(prices):
        return ProfitResult("missing_price", None, None, None, None, None)

    material_cost = sum(prices[item_id] * quantity for item_id, quantity in RECIPE.items())
    auction_fee = int(
        (Decimal(prices[PRODUCT_ID]) * fee_rate).quantize(Decimal("1"), ROUND_HALF_UP)
    )
    net_revenue = prices[PRODUCT_ID] - auction_fee
    net_profit = net_revenue - material_cost
    return ProfitResult(
        "ok", material_cost, auction_fee, net_revenue, net_profit,
        Decimal(net_profit) / Decimal(material_cost),
    )


def calculate_latest_file(input_dir: Path, fee_rate=DEFAULT_FEE_RATE) -> Path:
    input_path = input_dir / "alchemy_advisor_latest.csv"
    with input_path.open("r", encoding="utf-8", newline="") as handle:
        rows = list(csv.DictReader(handle))
    result = calculate_profit(rows, fee_rate)
    prices = valid_prices(rows)
    output_path = input_dir / "alchemy_profit_latest.csv"
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="", dir=input_dir, delete=False
        ) as handle:
            temporary_path = handle.name
            writer = csv.DictWriter(handle, fieldnames=OUTPUT_COLUMNS, lineterminator="\n")
            writer.writeheader()
            writer.writerow({
                "status": result.status,
                "winter_price_copper": prices.get(3819, ""),
                "firebloom_price_copper": prices.get(4625, ""),
                "leaded_vial_price_copper": prices.get(3372, ""),
                "potion_price_copper": prices.get(PRODUCT_ID, ""),
                "fee_rate": str(fee_rate),
                "material_cost_copper": result.material_cost_copper or "",
                "auction_fee_copper": result.auction_fee_copper or "",
                "net_revenue_copper": result.net_revenue_copper or "",
                "net_profit_copper": result.net_profit_copper or "",
                "profit_margin": "" if result.profit_margin is None else str(
                    result.profit_margin.quantize(Decimal("0.000001"))
                ),
            })
        os.replace(temporary_path, output_path)
        temporary_path = None
    finally:
        if temporary_path and os.path.exists(temporary_path):
            os.unlink(temporary_path)
    return output_path


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Calculate repair-potion profit from latest prices.")
    parser.add_argument("--input-dir", type=Path, required=True)
    parser.add_argument("--fee-rate", default=str(DEFAULT_FEE_RATE))
    args = parser.parse_args(argv)
    try:
        fee_rate = Decimal(args.fee_rate)
        if fee_rate < 0 or fee_rate >= 1:
            raise ValueError("fee rate must be at least 0 and less than 1")
        output_path = calculate_latest_file(args.input_dir, fee_rate)
    except (OSError, ValueError, csv.Error) as error:
        print(f"Profit calculation failed: {error}", file=sys.stderr)
        return 2
    print(f"Profit: {output_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
