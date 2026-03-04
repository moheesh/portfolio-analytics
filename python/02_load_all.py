"""
02_load_all.py — Master loader: CSV → Bronze (raw) → Silver (cleansed)
Loads all data files into Azure SQL following medallion architecture.

Usage: python 02_load_all.py
"""

import csv
import sys
from datetime import datetime
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))

from config import DATA_DIR, SQL_DIR, AZURE_SQL_SERVER, AZURE_SQL_DATABASE
from utils.db import get_connection, batch_insert, execute_sql_file, execute_nonquery
from utils.validators import validate_cusip, validate_rate, validate_date


# ─────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────

def read_csv(filename):
    """Read CSV from data folder, return list of dicts."""
    path = DATA_DIR / filename
    if not path.exists():
        print(f"    WARNING: {filename} not found — skipping")
        return []
    with open(path, "r", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def truncate(table):
    """Truncate a table before loading."""
    execute_nonquery(f"DELETE FROM {table}")


def log_load(table, rows_loaded, source):
    """Log the load to etl.PipelineRun."""
    try:
        execute_nonquery(
            "INSERT INTO etl.PipelineRun (PipelineName, RunStatus, RowsInserted, SourceName, TargetTable, EndTime) "
            "VALUES (?, 'Success', ?, ?, ?, SYSUTCDATETIME())",
            [f"Load_{table}", rows_loaded, source, table]
        )
    except Exception:
        pass  # Don't fail the load if logging fails


def print_step(step_num, total, description):
    print(f"\n  [{step_num}/{total}] {description}")


# ─────────────────────────────────────────────
# BRONZE LOADERS (raw — no transformation)
# ─────────────────────────────────────────────

def load_bronze_yield_curves():
    rows = read_csv("treasury_curves.csv")
    if not rows:
        return 0
    truncate("bronze.YieldCurveRaw")

    # Map CSV columns to bronze columns
    data = []
    for r in rows:
        data.append((
            r.get("CurveDate", ""),
            r.get("1 Mo", ""), r.get("2 Mo", ""), r.get("3 Mo", ""),
            r.get("4 Mo", ""), r.get("6 Mo", ""), r.get("1 Yr", ""),
            r.get("2 Yr", ""), r.get("3 Yr", ""), r.get("5 Yr", ""),
            r.get("7 Yr", ""), r.get("10 Yr", ""), r.get("20 Yr", ""),
            r.get("30 Yr", ""), "treasury_curves.csv"
        ))

    cols = ["CurveDate","Mo1","Mo2","Mo3","Mo4","Mo6","Yr1","Yr2","Yr3","Yr5","Yr7","Yr10","Yr20","Yr30","SourceFile"]
    n = batch_insert("bronze.YieldCurveRaw", cols, data)
    print(f"    bronze.YieldCurveRaw:          {n} rows")
    return n


def load_bronze_fed_funds():
    rows = read_csv("fed_funds.csv")
    if not rows:
        return 0
    truncate("bronze.FedFundsRaw")

    data = [(r.get("ObservationDate",""), r.get("FedFundsRate",""), "fed_funds.csv") for r in rows]
    n = batch_insert("bronze.FedFundsRaw", ["ObservationDate","FedFundsRate","SourceFile"], data)
    print(f"    bronze.FedFundsRaw:            {n} rows")
    return n


def load_bronze_securities():
    rows = read_csv("securities.csv")
    if not rows:
        return 0
    truncate("bronze.SecurityRaw")

    cols = ["CUSIP","SecurityName","Issuer","State","CouponRate","MaturityDate","DatedDate",
            "MoodyRating","SPRating","BondType","IsCallable","FirstCallDate","IsZeroCoupon","IsTaxExempt","Sector","SourceFile"]
    data = [tuple(r.get(c,"") for c in cols[:-1]) + ("securities.csv",) for r in rows]
    n = batch_insert("bronze.SecurityRaw", cols, data)
    print(f"    bronze.SecurityRaw:            {n} rows")
    return n


def load_bronze_trades():
    rows = read_csv("trades.csv")
    if not rows:
        return 0
    truncate("bronze.TradeRaw")

    cols = ["CUSIP","TradeDate","TradeTime","SettleDate","Price","Yield","ParTraded","DollarAmount","BuySell","SourceFile"]
    data = [tuple(r.get(c,"") for c in cols[:-1]) + ("trades.csv",) for r in rows]
    n = batch_insert("bronze.TradeRaw", cols, data)
    print(f"    bronze.TradeRaw:               {n} rows")
    return n


def load_bronze_holdings():
    rows = read_csv("holdings.csv")
    if not rows:
        return 0
    truncate("bronze.HoldingRaw")

    cols = ["AccountID","CUSIP","AsOfDate","FaceValue","BookValue","MarketValue",
            "AccruedInterest","YieldToMaturity","Duration","Convexity","SourceFile"]
    data = [tuple(r.get(c,"") for c in cols[:-1]) + ("holdings.csv",) for r in rows]
    n = batch_insert("bronze.HoldingRaw", cols, data)
    print(f"    bronze.HoldingRaw:             {n} rows")
    return n


def load_bronze_coupons():
    rows = read_csv("coupon_payments.csv")
    if not rows:
        return 0
    truncate("bronze.CouponPaymentRaw")

    cols = ["AccountID","CUSIP","PaymentDate","FaceValueHeld","CouponAmount","IsTaxExempt","SourceFile"]
    data = [tuple(r.get(c,"") for c in cols[:-1]) + ("coupon_payments.csv",) for r in rows]
    n = batch_insert("bronze.CouponPaymentRaw", cols, data)
    print(f"    bronze.CouponPaymentRaw:       {n} rows")
    return n


def load_bronze_performance():
    rows = read_csv("account_performance.csv")
    if not rows:
        return 0
    truncate("bronze.AccountPerformanceRaw")

    cols = ["AccountID","PeriodDate","BeginningMV","EndingMV","NetContributions",
            "IncomeEarned","RealizedGL","UnrealizedGL","MonthlyReturn","SourceFile"]
    data = [tuple(r.get(c,"") for c in cols[:-1]) + ("account_performance.csv",) for r in rows]
    n = batch_insert("bronze.AccountPerformanceRaw", cols, data)
    print(f"    bronze.AccountPerformanceRaw:  {n} rows")
    return n


# ─────────────────────────────────────────────
# SILVER LOADERS (cleansed — proper types, validated)
# ─────────────────────────────────────────────

def load_silver_clients():
    rows = read_csv("clients.csv")
    if not rows:
        return 0

    cols = ["ClientID","ClientName","ClientType","TaxStatus","RiskTolerance","InceptionDate"]
    data = [(int(r["ClientID"]), r["ClientName"], r["ClientType"],
             r["TaxStatus"], r["RiskTolerance"], r["InceptionDate"]) for r in rows]

    # MERGE via SQL
    with get_connection() as conn:
        cursor = conn.cursor()
        for d in data:
            cursor.execute("""
                MERGE silver.Client AS tgt
                USING (SELECT ? AS ClientID, ? AS ClientName, ? AS ClientType,
                              ? AS TaxStatus, ? AS RiskTolerance, ? AS InceptionDate) AS src
                ON tgt.ClientID = src.ClientID
                WHEN MATCHED THEN UPDATE SET
                    ClientName = src.ClientName, ModifiedDate = SYSUTCDATETIME()
                WHEN NOT MATCHED THEN INSERT
                    (ClientID, ClientName, ClientType, TaxStatus, RiskTolerance, InceptionDate)
                    VALUES (src.ClientID, src.ClientName, src.ClientType, src.TaxStatus,
                            src.RiskTolerance, src.InceptionDate);
            """, d)
        conn.commit()
    print(f"    silver.Client:                 {len(data)} rows")
    return len(data)


def load_silver_accounts():
    rows = read_csv("accounts.csv")
    if not rows:
        return 0

    with get_connection() as conn:
        cursor = conn.cursor()
        for r in rows:
            cursor.execute("""
                MERGE silver.Account AS tgt
                USING (SELECT ? AS AccountID, ? AS ClientID, ? AS AccountNumber,
                              ? AS AccountName, ? AS AccountType, ? AS CustodianName, ? AS OpenDate) AS src
                ON tgt.AccountID = src.AccountID
                WHEN MATCHED THEN UPDATE SET
                    AccountName = src.AccountName, ModifiedDate = SYSUTCDATETIME()
                WHEN NOT MATCHED THEN INSERT
                    (AccountID, ClientID, AccountNumber, AccountName, AccountType, CustodianName, OpenDate)
                    VALUES (src.AccountID, src.ClientID, src.AccountNumber, src.AccountName,
                            src.AccountType, src.CustodianName, src.OpenDate);
            """, (int(r["AccountID"]), int(r["ClientID"]), r["AccountNumber"],
                  r["AccountName"], r["AccountType"], r["CustodianName"], r["OpenDate"]))
        conn.commit()
    print(f"    silver.Account:                {len(rows)} rows")
    return len(rows)


def load_silver_securities():
    rows = read_csv("securities.csv")
    if not rows:
        return 0

    # Rating lookup maps
    with get_connection() as conn:
        cursor = conn.cursor()

        # Build rating lookup
        cursor.execute("SELECT CreditRatingID, Agency, Rating FROM silver.CreditRating")
        ratings = {(row[1], row[2]): row[0] for row in cursor.fetchall()}

        # Bond type lookup
        cursor.execute("SELECT BondTypeID, BondTypeName FROM silver.BondType")
        bond_types = {row[1]: row[0] for row in cursor.fetchall()}

        # Category lookup
        cursor.execute("SELECT CategoryID, CategoryName FROM silver.MuniBondCategory")
        categories = {row[1]: row[0] for row in cursor.fetchall()}

        loaded = 0
        skipped = 0
        for r in rows:
            cusip = r["CUSIP"].strip()

            # Validate CUSIP
            if not validate_cusip(cusip):
                skipped += 1
                continue

            # Map ratings
            moody_id = ratings.get(("Moody's", r.get("MoodyRating","")))
            sp_id = ratings.get(("S&P", r.get("SPRating","")))

            # Map bond type
            bt = r.get("BondType", "")
            if bt == "GO":
                bond_type_id = bond_types.get("Municipal", 1)
                cat_id = categories.get("General Obligation", 1)
            elif bt == "Revenue":
                bond_type_id = bond_types.get("Municipal", 1)
                cat_id = categories.get("Revenue", 2)
            else:
                bond_type_id = bond_types.get("Municipal", 1)
                cat_id = None

            # Zero coupon override
            is_zero = int(r.get("IsZeroCoupon", 0))
            if is_zero:
                cat_id = categories.get("Zero-Coupon", 3)

            coupon = float(r.get("CouponRate", 0))
            is_callable = int(r.get("IsCallable", 0))
            call_date = r.get("FirstCallDate", "") or None
            if not call_date or call_date.strip() == "":
                call_date = None

            cursor.execute("""
                MERGE silver.Security AS tgt
                USING (SELECT ? AS CUSIP) AS src ON tgt.CUSIP = src.CUSIP
                WHEN MATCHED THEN UPDATE SET
                    SecurityName = ?, ModifiedDate = SYSUTCDATETIME()
                WHEN NOT MATCHED THEN INSERT
                    (CUSIP, SecurityName, BondTypeID, CategoryID, Issuer, StateCode,
                     CouponRate, CouponFrequency, MaturityDate, IssueDate,
                     IsCallable, FirstCallDate, IsZeroCoupon, IsTaxExempt,
                     MoodyRatingID, SPRatingID, Sector)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, (
                cusip, r["SecurityName"],
                cusip, r["SecurityName"], bond_type_id, cat_id, r["Issuer"], r["State"],
                coupon, 0 if is_zero else 2, r["MaturityDate"], r["DatedDate"],
                is_callable, call_date, is_zero, int(r.get("IsTaxExempt", 1)),
                moody_id, sp_id, r.get("Sector", "")
            ))
            loaded += 1

        conn.commit()

    print(f"    silver.Security:               {loaded} rows ({skipped} skipped)")
    return loaded


def load_silver_yield_curves():
    """Transform bronze yield curves → silver with proper types and unpivoted tenors."""
    tenor_map = {
        "Mo1": ("1M", 0.08), "Mo2": ("2M", 0.17), "Mo3": ("3M", 0.25),
        "Mo4": ("4M", 0.33), "Mo6": ("6M", 0.50), "Yr1": ("1Y", 1.0),
        "Yr2": ("2Y", 2.0), "Yr3": ("3Y", 3.0), "Yr5": ("5Y", 5.0),
        "Yr7": ("7Y", 7.0), "Yr10": ("10Y", 10.0), "Yr20": ("20Y", 20.0),
        "Yr30": ("30Y", 30.0),
    }

    with get_connection() as conn:
        cursor = conn.cursor()

        # Read from bronze
        cursor.execute("SELECT * FROM bronze.YieldCurveRaw")
        columns = [desc[0] for desc in cursor.description]
        bronze_rows = [dict(zip(columns, row)) for row in cursor.fetchall()]

        loaded = 0
        for row in bronze_rows:
            curve_date = row.get("CurveDate", "")
            if not curve_date:
                continue

            # Parse date
            for fmt in ("%m/%d/%Y", "%Y-%m-%d", "%m/%d/%y"):
                try:
                    parsed_date = datetime.strptime(str(curve_date).strip(), fmt).strftime("%Y-%m-%d")
                    break
                except ValueError:
                    parsed_date = None
            if not parsed_date:
                continue

            for bronze_col, (tenor, tenor_years) in tenor_map.items():
                val = row.get(bronze_col, "")
                if val is None or str(val).strip() in ("", "N/A"):
                    continue
                try:
                    yield_val = float(val)
                except (ValueError, TypeError):
                    continue

                cursor.execute("""
                    MERGE silver.YieldCurve AS tgt
                    USING (SELECT ? AS CurveDate, 'UST' AS CurveType, ? AS Tenor) AS src
                    ON tgt.CurveDate = src.CurveDate AND tgt.CurveType = src.CurveType AND tgt.Tenor = src.Tenor
                    WHEN MATCHED THEN UPDATE SET Yield = ?
                    WHEN NOT MATCHED THEN INSERT
                        (CurveDate, CurveType, Tenor, TenorYears, Yield)
                        VALUES (?, 'UST', ?, ?, ?);
                """, (parsed_date, tenor, yield_val, parsed_date, tenor, tenor_years, yield_val))
                loaded += 1

        conn.commit()

    print(f"    silver.YieldCurve:             {loaded} rows")
    return loaded


def load_silver_fed_funds():
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.execute("SELECT ObservationDate, FedFundsRate FROM bronze.FedFundsRaw")
        bronze_rows = cursor.fetchall()

        loaded = 0
        for obs_date, rate in bronze_rows:
            if not obs_date or not rate or str(rate).strip() in ("", ".", "N/A"):
                continue
            try:
                rate_val = float(rate)
            except (ValueError, TypeError):
                continue

            cursor.execute("""
                MERGE silver.FedFundsRate AS tgt
                USING (SELECT ? AS ObservationDate) AS src
                ON tgt.ObservationDate = src.ObservationDate
                WHEN MATCHED THEN UPDATE SET Rate = ?
                WHEN NOT MATCHED THEN INSERT (ObservationDate, Rate) VALUES (?, ?);
            """, (obs_date, rate_val, obs_date, rate_val))
            loaded += 1

        conn.commit()

    print(f"    silver.FedFundsRate:            {loaded} rows")
    return loaded


def load_silver_daily_prices():
    """Load trade prices into silver.DailyPrice — aggregated to one price per security per day."""
    with get_connection() as conn:
        cursor = conn.cursor()

        # Get CUSIP → SecurityID map
        cursor.execute("SELECT SecurityID, CUSIP FROM silver.Security")
        sec_map = {row[1]: row[0] for row in cursor.fetchall()}

        # Read bronze trades
        cursor.execute("SELECT CUSIP, TradeDate, Price, Yield FROM bronze.TradeRaw")
        bronze_rows = cursor.fetchall()

        # Aggregate: last price per CUSIP per day
        daily = {}
        for cusip, trade_date, price, yld in bronze_rows:
            cusip = str(cusip).strip()
            sec_id = sec_map.get(cusip)
            if not sec_id:
                continue
            try:
                p = float(price)
                y = float(yld) if yld else None
            except (ValueError, TypeError):
                continue
            key = (sec_id, str(trade_date).strip())
            daily[key] = (p, y)  # Last one wins

        loaded = 0
        for (sec_id, price_date), (mid_price, ytm) in daily.items():
            cursor.execute("""
                MERGE silver.DailyPrice AS tgt
                USING (SELECT ? AS SecurityID, ? AS PriceDate) AS src
                ON tgt.SecurityID = src.SecurityID AND tgt.PriceDate = src.PriceDate
                WHEN MATCHED THEN UPDATE SET MidPrice = ?, YieldToMaturity = ?
                WHEN NOT MATCHED THEN INSERT
                    (SecurityID, PriceDate, MidPrice, YieldToMaturity)
                    VALUES (?, ?, ?, ?);
            """, (sec_id, price_date, mid_price, ytm, sec_id, price_date, mid_price, ytm))
            loaded += 1

        conn.commit()

    print(f"    silver.DailyPrice:             {loaded} rows")
    return loaded


def load_silver_holdings():
    with get_connection() as conn:
        cursor = conn.cursor()

        # CUSIP → SecurityID
        cursor.execute("SELECT SecurityID, CUSIP FROM silver.Security")
        sec_map = {row[1]: row[0] for row in cursor.fetchall()}

        rows = read_csv("holdings.csv")
        loaded = 0
        for r in rows:
            sec_id = sec_map.get(r["CUSIP"].strip())
            if not sec_id:
                continue

            cursor.execute("""
                MERGE silver.Holding AS tgt
                USING (SELECT ? AS AccountID, ? AS SecurityID, ? AS AsOfDate) AS src
                ON tgt.AccountID = src.AccountID AND tgt.SecurityID = src.SecurityID AND tgt.AsOfDate = src.AsOfDate
                WHEN MATCHED THEN UPDATE SET
                    FaceValue = ?, BookValue = ?, MarketValue = ?, AccruedInterest = ?,
                    YieldToMaturity = ?, Duration = ?, Convexity = ?
                WHEN NOT MATCHED THEN INSERT
                    (AccountID, SecurityID, AsOfDate, FaceValue, BookValue, MarketValue,
                     AccruedInterest, YieldToMaturity, Duration, Convexity)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, (
                int(r["AccountID"]), sec_id, r["AsOfDate"],
                float(r["FaceValue"]), float(r["BookValue"]), float(r["MarketValue"]),
                float(r["AccruedInterest"]), float(r["YieldToMaturity"]),
                float(r["Duration"]), float(r["Convexity"]),
                int(r["AccountID"]), sec_id, r["AsOfDate"],
                float(r["FaceValue"]), float(r["BookValue"]), float(r["MarketValue"]),
                float(r["AccruedInterest"]), float(r["YieldToMaturity"]),
                float(r["Duration"]), float(r["Convexity"])
            ))
            loaded += 1

        conn.commit()

    print(f"    silver.Holding:                {loaded} rows")
    return loaded


def load_silver_coupons():
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.execute("SELECT SecurityID, CUSIP FROM silver.Security")
        sec_map = {row[1]: row[0] for row in cursor.fetchall()}

        rows = read_csv("coupon_payments.csv")
        loaded = 0
        for r in rows:
            sec_id = sec_map.get(r["CUSIP"].strip())
            if not sec_id:
                continue

            cursor.execute("""
                INSERT INTO silver.CouponPayment
                    (AccountID, SecurityID, PaymentDate, FaceValueHeld, CouponAmount, IsTaxExempt)
                VALUES (?, ?, ?, ?, ?, ?)
            """, (int(r["AccountID"]), sec_id, r["PaymentDate"],
                  float(r["FaceValueHeld"]), float(r["CouponAmount"]), int(r["IsTaxExempt"])))
            loaded += 1

        conn.commit()

    print(f"    silver.CouponPayment:          {loaded} rows")
    return loaded


def load_silver_performance():
    rows = read_csv("account_performance.csv")
    if not rows:
        return 0

    with get_connection() as conn:
        cursor = conn.cursor()
        for r in rows:
            cursor.execute("""
                MERGE silver.AccountPerformance AS tgt
                USING (SELECT ? AS AccountID, ? AS PeriodDate) AS src
                ON tgt.AccountID = src.AccountID AND tgt.PeriodDate = src.PeriodDate
                WHEN MATCHED THEN UPDATE SET
                    BeginningMV = ?, EndingMV = ?, IncomeEarned = ?,
                    UnrealizedGL = ?, MonthlyReturn = ?
                WHEN NOT MATCHED THEN INSERT
                    (AccountID, PeriodDate, BeginningMV, EndingMV, NetContributions,
                     IncomeEarned, RealizedGL, UnrealizedGL, MonthlyReturn)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, (
                int(r["AccountID"]), r["PeriodDate"],
                float(r["BeginningMV"]), float(r["EndingMV"]),
                float(r["IncomeEarned"]), float(r["UnrealizedGL"]), float(r["MonthlyReturn"]),
                int(r["AccountID"]), r["PeriodDate"],
                float(r["BeginningMV"]), float(r["EndingMV"]), float(r["NetContributions"]),
                float(r["IncomeEarned"]), float(r["RealizedGL"]),
                float(r["UnrealizedGL"]), float(r["MonthlyReturn"])
            ))
        conn.commit()

    print(f"    silver.AccountPerformance:     {len(rows)} rows")
    return len(rows)


# ─────────────────────────────────────────────
# MAIN
# ─────────────────────────────────────────────

def main():
    total_steps = 14
    print("=" * 60)
    print("  PORTFOLIO ANALYTICS — Data Load Pipeline")
    print(f"  Server:   {AZURE_SQL_SERVER}")
    print(f"  Database: {AZURE_SQL_DATABASE}")
    print(f"  Source:   {DATA_DIR}")
    print("=" * 60)

    # ── BRONZE ──
    print("\n" + "─" * 60)
    print("  BRONZE LAYER — Loading raw data")
    print("─" * 60)

    print_step(1,  total_steps, "Yield curves → bronze")
    load_bronze_yield_curves()

    print_step(2,  total_steps, "Fed Funds → bronze")
    load_bronze_fed_funds()

    print_step(3,  total_steps, "Securities → bronze")
    load_bronze_securities()

    print_step(4,  total_steps, "Trades → bronze")
    load_bronze_trades()

    print_step(5,  total_steps, "Holdings → bronze")
    load_bronze_holdings()

    print_step(6,  total_steps, "Coupon payments → bronze")
    load_bronze_coupons()

    print_step(7,  total_steps, "Account performance → bronze")
    load_bronze_performance()

    # ── SILVER ──
    print("\n" + "─" * 60)
    print("  SILVER LAYER — Cleansing & conforming")
    print("─" * 60)

    print_step(8,  total_steps, "Clients → silver")
    load_silver_clients()

    print_step(9,  total_steps, "Accounts → silver")
    load_silver_accounts()

    print_step(10, total_steps, "Securities → silver (with CUSIP validation)")
    load_silver_securities()

    print_step(11, total_steps, "Yield curves → silver (unpivot bronze → tenor rows)")
    load_silver_yield_curves()

    print_step(12, total_steps, "Fed Funds → silver")
    load_silver_fed_funds()

    print_step(13, total_steps, "Daily prices → silver (aggregate trades by day)")
    load_silver_daily_prices()

    print_step(14, total_steps, "Holdings + Coupons + Performance → silver")
    load_silver_holdings()
    load_silver_coupons()
    load_silver_performance()

    # ── DONE ──
    print("\n" + "=" * 60)
    print("  Data load complete! Bronze + Silver layers populated.")
    print("=" * 60)
    print("\n  To verify, run:")
    print("    python verify_load.py")


if __name__ == "__main__":
    main()