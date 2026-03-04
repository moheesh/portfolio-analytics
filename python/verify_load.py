"""
verify_load.py — Check row counts across all Bronze and Silver tables.
Usage: python verify_load.py
"""

import sys
from pathlib import Path
sys.path.append(str(Path(__file__).resolve().parent))

from utils.db import execute_query

TABLES = [
    ("BRONZE", "bronze.YieldCurveRaw"),
    ("BRONZE", "bronze.FedFundsRaw"),
    ("BRONZE", "bronze.SecurityRaw"),
    ("BRONZE", "bronze.TradeRaw"),
    ("BRONZE", "bronze.HoldingRaw"),
    ("BRONZE", "bronze.CouponPaymentRaw"),
    ("BRONZE", "bronze.AccountPerformanceRaw"),
    ("SILVER", "silver.BondType"),
    ("SILVER", "silver.CreditRating"),
    ("SILVER", "silver.MuniBondCategory"),
    ("SILVER", "silver.State"),
    ("SILVER", "silver.Client"),
    ("SILVER", "silver.Account"),
    ("SILVER", "silver.Security"),
    ("SILVER", "silver.YieldCurve"),
    ("SILVER", "silver.FedFundsRate"),
    ("SILVER", "silver.DailyPrice"),
    ("SILVER", "silver.Holding"),
    ("SILVER", "silver.CouponPayment"),
    ("SILVER", "silver.AccountPerformance"),
    ("ETL",    "etl.PipelineRun"),
]

def main():
    print("=" * 60)
    print("  PORTFOLIO ANALYTICS — Data Verification")
    print("=" * 60)
    print(f"\n  {'Layer':<8} {'Table':<38} {'Rows':>8}")
    print("  " + "─" * 56)

    total = 0
    for layer, table in TABLES:
        try:
            result = execute_query(f"SELECT COUNT(*) AS cnt FROM {table}")
            count = result[0]["cnt"]
        except Exception as e:
            count = f"ERR"
        
        status = "✓" if isinstance(count, int) and count > 0 else " "
        print(f"  {layer:<8} {table:<38} {str(count):>8}  {status}")
        if isinstance(count, int):
            total += count

    print("  " + "─" * 56)
    print(f"  {'TOTAL':<8} {'':<38} {total:>8}")
    print("\n" + "=" * 60)


if __name__ == "__main__":
    main()