"""
01_generate_data.py — Generate all CSV data files.
Treasury yield curves + Fed Funds = REAL data from government APIs.
Securities, trades, clients, holdings = realistic simulated data.

Usage: python 01_generate_data.py
"""

import os, csv, random, sys
from datetime import datetime, timedelta, date
from pathlib import Path

import numpy as np
import requests

sys.path.append(str(Path(__file__).resolve().parent))
from config import DATA_DIR

random.seed(42)
np.random.seed(42)
os.makedirs(DATA_DIR, exist_ok=True)


def write_csv(filename, rows, fieldnames):
    """Write list of dicts to CSV."""
    path = DATA_DIR / filename
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(rows)
    print(f"    {filename:35s} {len(rows):>6} rows")
    return path


# ─────────────────────────────────────────────
# 1. TREASURY YIELD CURVES (REAL DATA)
# ─────────────────────────────────────────────
print("\n[1/7] Fetching Treasury yield curves...")

TENORS = ["1 Mo","2 Mo","3 Mo","4 Mo","6 Mo","1 Yr","2 Yr","3 Yr","5 Yr","7 Yr","10 Yr","20 Yr","30 Yr"]

curves = []
for year in [2025, 2026]:
    url = (
        f"https://home.treasury.gov/resource-center/data-chart-center/"
        f"interest-rates/daily-treasury-rates.csv/all/"
        f"{year}?type=daily_treasury_yield_curve&field_tdr_date_value={year}&page&_format=csv"
    )
    try:
        r = requests.get(url, timeout=30)
        if r.status_code == 200 and len(r.text) > 200:
            lines = r.text.strip().split("\n")
            reader = csv.DictReader(lines)
            for row in reader:
                d = row.get("Date", "")
                if not d:
                    continue
                entry = {"CurveDate": d}
                for t in TENORS:
                    entry[t] = row.get(t, "")
                curves.append(entry)
            print(f"    {year}: fetched {len([c for c in curves if str(year) in c['CurveDate']])} days")
    except Exception as e:
        print(f"    {year}: API unavailable ({e})")

if not curves:
    print("    Generating fallback yield curve data...")
    base = [4.32,4.33,4.31,4.35,4.28,4.18,4.22,4.25,4.35,4.42,4.52,4.78,4.68]
    d = date(2025, 12, 1)
    while d <= date(2026, 3, 3):
        if d.weekday() < 5:
            drift = np.cumsum(np.random.normal(0, 0.008, 13))
            entry = {"CurveDate": d.strftime("%m/%d/%Y")}
            for i, t in enumerate(TENORS):
                entry[t] = f"{max(0.01, base[i] + drift[i]):.2f}"
            curves.append(entry)
        d += timedelta(days=1)

write_csv("treasury_curves.csv", curves, ["CurveDate"] + TENORS)


# ─────────────────────────────────────────────
# 2. FED FUNDS RATE (REAL DATA)
# ─────────────────────────────────────────────
print("\n[2/7] Fetching Fed Funds rate...")

fed_rows = []
try:
    r = requests.get("https://fred.stlouisfed.org/graph/fredgraph.csv?id=FEDFUNDS", timeout=15)
    if r.status_code == 200:
        lines = r.text.strip().split("\n")
        reader = csv.DictReader(lines)
        for row in reader:
            d = row.get("DATE", "")
            val = row.get("FEDFUNDS", "")
            if d and d >= "2025-01-01" and val and val != ".":
                fed_rows.append({"ObservationDate": d, "FedFundsRate": val})
except Exception as e:
    print(f"    FRED unavailable ({e})")

if not fed_rows:
    print("    Generating fallback Fed Funds data...")
    for m in range(1, 13):
        fed_rows.append({"ObservationDate": f"2025-{m:02d}-01", "FedFundsRate": "4.33"})

write_csv("fed_funds.csv", fed_rows, ["ObservationDate", "FedFundsRate"])


# ─────────────────────────────────────────────
# 3. SECURITIES — Realistic MN Municipal Bonds
# ─────────────────────────────────────────────
print("\n[3/7] Generating municipal bond universe...")

MN_ISSUERS = [
    ("600553", "State of Minnesota",               "General Government", "GO"),
    ("603820", "City of Minneapolis",               "General Government", "GO"),
    ("410423", "Hennepin County",                   "General Government", "GO"),
    ("718806", "City of Saint Paul",                "General Government", "GO"),
    ("603789", "Minneapolis School District",       "Education",          "GO"),
    ("574193", "Metropolitan Council",              "Transportation",     "Revenue"),
    ("914042", "University of Minnesota",           "Education",          "Revenue"),
    ("565255", "Mayo Clinic Health System",         "Healthcare",         "Revenue"),
    ("603901", "Minnesota Housing Finance Agency",  "Housing",            "Revenue"),
    ("232220", "Dakota County",                     "General Government", "GO"),
    ("780548", "Roseville Independent School Dist", "Education",          "GO"),
    ("690367", "City of Plymouth",                  "General Government", "GO"),
    ("851716", "City of St Cloud",                  "General Government", "GO"),
    ("262534", "City of Duluth",                    "General Government", "GO"),
    ("717031", "St Paul Port Authority",            "Transportation",     "Revenue"),
    ("574177", "Metropolitan Airports Commission",  "Transportation",     "Revenue"),
    ("603899", "MN Public Facilities Authority",    "Water/Sewer",        "Revenue"),
    ("603885", "MN Agricultural & Economic Dev",    "General Government", "Revenue"),
    ("114861", "City of Bloomington",               "General Government", "GO"),
    ("266345", "City of Eagan",                     "General Government", "GO"),
]

MOODY = ["Aaa","Aa1","Aa2","Aa3","A1","A2","A3","Baa1"]
SP    = ["AAA","AA+","AA","AA-","A+","A","A-","BBB+"]
MW    = [0.05, 0.20, 0.30, 0.20, 0.10, 0.08, 0.05, 0.02]


def cusip_check_digit(cusip8):
    total = 0
    for i, c in enumerate(cusip8):
        v = int(c) if c.isdigit() else ord(c) - 55
        if i % 2 == 1:
            v *= 2
        total += v // 10 + v % 10
    return str((10 - (total % 10)) % 10)


securities = []
today = date.today()

for cusip6, issuer, sector, bond_type in MN_ISSUERS:
    n_bonds = random.choice([1, 1, 2])
    for b in range(n_bonds):
        issue_id = f"{chr(65 + b)}{random.randint(1, 9)}"
        cusip8 = f"{cusip6}{issue_id}"
        cusip = cusip8 + cusip_check_digit(cusip8)

        yrs = random.choice([2, 3, 5, 7, 10, 12, 15, 20, 25, 30])
        mat = (today + timedelta(days=yrs * 365)).replace(day=1)
        issued = (today - timedelta(days=random.randint(1, min(10, yrs)) * 365)).replace(day=15)

        is_zero = 1 if random.random() < 0.12 else 0
        coupon = 0.0 if is_zero else round(max(2.0, min(6.0, random.gauss(3.5 + yrs * 0.05, 0.5) * 8)) / 8, 3)

        is_callable = 1 if yrs >= 10 and random.random() < 0.4 else 0
        call_date = ""
        if is_callable:
            cd = issued + timedelta(days=random.choice([5, 7, 10]) * 365)
            call_date = cd.strftime("%Y-%m-%d") if cd < mat else ""
            is_callable = 1 if call_date else 0

        securities.append({
            "CUSIP": cusip,
            "SecurityName": f"{issuer} {bond_type} Bonds {mat.year}",
            "Issuer": issuer,
            "State": "MN",
            "CouponRate": coupon,
            "MaturityDate": mat.strftime("%Y-%m-%d"),
            "DatedDate": issued.strftime("%Y-%m-%d"),
            "MoodyRating": np.random.choice(MOODY, p=MW),
            "SPRating": np.random.choice(SP, p=MW),
            "BondType": bond_type,
            "IsCallable": is_callable,
            "FirstCallDate": call_date,
            "IsZeroCoupon": is_zero,
            "IsTaxExempt": 0 if random.random() < 0.05 else 1,
            "Sector": sector,
        })

write_csv("securities.csv", securities, list(securities[0].keys()))


# ─────────────────────────────────────────────
# 4. TRADE / PRICE DATA
# ─────────────────────────────────────────────
print("\n[4/7] Generating trade price data...")

trades = []
start = today - timedelta(days=90)
trading_days = [start + timedelta(days=i) for i in range(90) if (start + timedelta(days=i)).weekday() < 5]

for sec in securities:
    yrs = (datetime.strptime(sec["MaturityDate"], "%Y-%m-%d").date() - today).days / 365.25

    if sec["IsZeroCoupon"]:
        base_price = max(40, 100 - yrs * 2.5)
    else:
        base_price = max(85, min(115, 100 + (sec["CouponRate"] - 4.0) * 4))

    n = random.randint(8, 20)
    days = sorted(random.sample(trading_days, min(n, len(trading_days))))
    price = base_price

    for td in days:
        price = max(60, min(120, price + random.gauss(0, 0.15)))

        if sec["IsZeroCoupon"]:
            ytm = ((100 / price) ** (1 / max(yrs, 0.5)) - 1) * 100
        else:
            ytm = (sec["CouponRate"] / price) * 100 + (100 - price) / max(yrs, 0.5) / price * 100
        ytm = max(0.5, min(8.0, ytm))

        par = random.choice([5000, 10000, 25000, 50000, 100000, 250000, 500000])
        trades.append({
            "CUSIP": sec["CUSIP"],
            "TradeDate": td.strftime("%Y-%m-%d"),
            "TradeTime": f"{random.randint(8,16):02d}:{random.randint(0,59):02d}:{random.randint(0,59):02d}",
            "SettleDate": (td + timedelta(days=2)).strftime("%Y-%m-%d"),
            "Price": round(price, 4),
            "Yield": round(ytm, 4),
            "ParTraded": par,
            "DollarAmount": round(price / 100 * par, 2),
            "BuySell": random.choice(["B", "S"]),
        })

write_csv("trades.csv", trades, list(trades[0].keys()))


# ─────────────────────────────────────────────
# 5. CLIENTS & ACCOUNTS
# ─────────────────────────────────────────────
print("\n[5/7] Generating clients and accounts...")

clients = [
    {"ClientID": 1, "ClientName": "Northland Family Office LLC",       "ClientType": "Family Office", "TaxStatus": "Taxable",    "RiskTolerance": "Moderate",     "InceptionDate": "2018-03-15"},
    {"ClientID": 2, "ClientName": "Twin Cities Community Foundation",  "ClientType": "Foundation",    "TaxStatus": "Tax-Exempt", "RiskTolerance": "Conservative", "InceptionDate": "2015-06-01"},
    {"ClientID": 3, "ClientName": "Robert & Linda Gustafson",         "ClientType": "Individual",    "TaxStatus": "Taxable",    "RiskTolerance": "Conservative", "InceptionDate": "2020-01-10"},
]
accounts = [
    {"AccountID": 1, "ClientID": 1, "AccountNumber": "SCH-10045821", "AccountName": "Northland Muni Core",            "AccountType": "SMA", "CustodianName": "Schwab", "OpenDate": "2018-03-15"},
    {"AccountID": 2, "ClientID": 1, "AccountNumber": "SCH-10045822", "AccountName": "Northland Tax-Exempt Income",     "AccountType": "SMA", "CustodianName": "Schwab", "OpenDate": "2019-01-20"},
    {"AccountID": 3, "ClientID": 2, "AccountNumber": "SCH-10078934", "AccountName": "TCCF Fixed Income",               "AccountType": "SMA", "CustodianName": "Schwab", "OpenDate": "2015-06-01"},
    {"AccountID": 4, "ClientID": 3, "AccountNumber": "SCH-10092117", "AccountName": "Gustafson Muni Ladder",           "AccountType": "SMA", "CustodianName": "Schwab", "OpenDate": "2020-01-10"},
    {"AccountID": 5, "ClientID": 1, "AccountNumber": "SCH-10045830", "AccountName": "Northland Zero-Coupon Strategy",  "AccountType": "SMA", "CustodianName": "Schwab", "OpenDate": "2021-06-01"},
]

write_csv("clients.csv", clients, list(clients[0].keys()))
write_csv("accounts.csv", accounts, list(accounts[0].keys()))


# ─────────────────────────────────────────────
# 6. HOLDINGS, COUPONS, PERFORMANCE
# ─────────────────────────────────────────────
print("\n[6/7] Generating holdings snapshots...")

acct_bonds = {
    1: securities[0:8],
    2: securities[8:14],
    3: securities[14:22],
    4: securities[4:10],
    5: [s for s in securities if s["IsZeroCoupon"]],
}
if len(acct_bonds[5]) < 3:
    acct_bonds[5] = securities[-3:]

month_ends = []
d = today.replace(day=1) - timedelta(days=1)
for _ in range(3):
    month_ends.append(d)
    d = d.replace(day=1) - timedelta(days=1)
month_ends.reverse()

holdings = []
coupons = []

for acct_id, bonds in acct_bonds.items():
    for sec in bonds:
        yrs = (datetime.strptime(sec["MaturityDate"], "%Y-%m-%d").date() - today).days / 365.25
        face = random.choice([100000, 250000, 500000, 750000, 1000000])
        bond_trades = sorted([t for t in trades if t["CUSIP"] == sec["CUSIP"]], key=lambda x: x["TradeDate"])

        for me in month_ends:
            me_str = me.strftime("%Y-%m-%d")
            relevant = [t for t in bond_trades if t["TradeDate"] <= me_str]
            price = relevant[-1]["Price"] if relevant else 100.0
            ytm = relevant[-1]["Yield"] if relevant else (sec["CouponRate"] if sec["CouponRate"] > 0 else 3.5)

            mv = round(face * price / 100, 2)
            bv = round(face * (100 + random.uniform(-2, 2)) / 100, 2)
            accrued = round(face * sec["CouponRate"] / 100 / 12 * random.randint(1, 6), 2) if sec["CouponRate"] > 0 else 0
            dur = round(max(0.5, min(25, yrs * (1.0 if sec["IsZeroCoupon"] else 0.7))), 2)
            conv = round(dur * dur * 0.01 + random.uniform(0, 0.5), 2)

            holdings.append({
                "AccountID": acct_id, "CUSIP": sec["CUSIP"], "AsOfDate": me_str,
                "FaceValue": face, "BookValue": bv, "MarketValue": mv,
                "AccruedInterest": accrued, "YieldToMaturity": round(ytm, 4),
                "Duration": dur, "Convexity": conv,
            })

            if sec["CouponRate"] > 0:
                coupons.append({
                    "AccountID": acct_id, "CUSIP": sec["CUSIP"], "PaymentDate": me_str,
                    "FaceValueHeld": face,
                    "CouponAmount": round(face * sec["CouponRate"] / 100 / 2, 2),
                    "IsTaxExempt": sec["IsTaxExempt"],
                })

write_csv("holdings.csv", holdings, list(holdings[0].keys()))
write_csv("coupon_payments.csv", coupons, list(coupons[0].keys()))


# ─────────────────────────────────────────────
# 7. ACCOUNT PERFORMANCE
# ─────────────────────────────────────────────
print("\n[7/7] Generating account performance...")

perf = []
for acct_id in acct_bonds:
    acct_h = [h for h in holdings if h["AccountID"] == acct_id]
    for i, me in enumerate(month_ends):
        me_str = me.strftime("%Y-%m-%d")
        snap = [h for h in acct_h if h["AsOfDate"] == me_str]
        end_mv = sum(h["MarketValue"] for h in snap)
        income = sum(c["CouponAmount"] for c in coupons if c["AccountID"] == acct_id and c["PaymentDate"] == me_str)

        if i == 0:
            begin_mv = round(end_mv * random.uniform(0.98, 1.02), 2)
        else:
            prev = month_ends[i - 1].strftime("%Y-%m-%d")
            begin_mv = round(sum(h["MarketValue"] for h in acct_h if h["AsOfDate"] == prev), 2)

        unrealized = round(sum(h["MarketValue"] - h["BookValue"] for h in snap), 2)
        monthly_ret = round((end_mv - begin_mv + income) / begin_mv, 6) if begin_mv > 0 else 0

        perf.append({
            "AccountID": acct_id, "PeriodDate": me_str,
            "BeginningMV": begin_mv, "EndingMV": round(end_mv, 2),
            "NetContributions": 0, "IncomeEarned": round(income, 2),
            "RealizedGL": 0, "UnrealizedGL": unrealized, "MonthlyReturn": monthly_ret,
        })

write_csv("account_performance.csv", perf, list(perf[0].keys()))


# ─────────────────────────────────────────────
# SUMMARY
# ─────────────────────────────────────────────
print("\n" + "=" * 55)
print("  Data generation complete!")
print(f"  All files saved to: {DATA_DIR}")
print("=" * 55)