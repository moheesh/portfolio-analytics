"""
Deploy database schema to Azure SQL.
Handles full deploy and incremental deploy (skip already-deployed steps).

Usage:
  python deploy_schema.py          Deploy all SQL scripts in order
  python deploy_schema.py --from 3 Deploy from script 03 onwards
  python deploy_schema.py --only 3 Deploy only script 03
"""

import sys
import argparse
from pathlib import Path
sys.path.append(str(Path(__file__).resolve().parent))

from utils.db import execute_sql_file
from config import SQL_DIR, AZURE_SQL_SERVER, AZURE_SQL_DATABASE

SCRIPTS = [
    ("01_create_schema.sql",       "Creating tables (Bronze, Silver, ETL)"),
    ("02_reference_data.sql",      "Loading reference data"),
    ("03_views.sql",               "Creating Gold layer views"),
    ("04_stored_procedures.sql",   "Creating stored procedures"),
    ("05_functions.sql",           "Creating functions"),
    ("06_etl_framework.sql",       "Creating ETL framework"),
    ("07_transform_procedures.sql", "Creating Silver transform procedures"),
]


def deploy(scripts):
    print("=" * 60)
    print("  PORTFOLIO ANALYTICS — Schema Deployment")
    print(f"  Server:   {AZURE_SQL_SERVER}")
    print(f"  Database: {AZURE_SQL_DATABASE}")
    print("=" * 60)

    for filename, description in scripts:
        filepath = SQL_DIR / filename
        if not filepath.exists():
            print(f"\n  SKIP  {filename} — file not found")
            continue

        print(f"\n  [{filename}] {description}...")
        try:
            execute_sql_file(filepath)
            print(f"  DONE  {filename}")
        except Exception as e:
            print(f"  FAIL  {filename}: {e}")
            print("\nDeployment stopped. Fix the error and re-run.")
            print(f"  Tip: to resume from this script, run:")
            print(f"    python deploy_schema.py --from {filename[:2]}")
            sys.exit(1)

    print("\n" + "=" * 60)
    print("  Deployment complete!")
    print("=" * 60)


def main():
    parser = argparse.ArgumentParser(description="Deploy SQL scripts to Azure SQL")
    parser.add_argument("--from-step", type=int, help="Start from script number (e.g., 3 for 03_views.sql)")
    parser.add_argument("--only", type=int, help="Run only this script number (e.g., 3 for 03_views.sql)")
    args = parser.parse_args()

    if args.only:
        # Run a single script
        filtered = [(f, d) for f, d in SCRIPTS if f.startswith(f"{args.only:02d}")]
        if not filtered:
            print(f"No script found starting with {args.only:02d}")
            sys.exit(1)
        deploy(filtered)
    elif args.from_step:
        # Run from a specific script onwards
        filtered = [(f, d) for f, d in SCRIPTS if int(f[:2]) >= args.from_step]
        deploy(filtered)
    else:
        # Run all
        deploy(SCRIPTS)


if __name__ == "__main__":
    main()