"""
Database utilities — connection manager, retry logic, batch operations.
"""

import time
import pyodbc
from contextlib import contextmanager
from pathlib import Path

import sys
sys.path.append(str(Path(__file__).resolve().parent.parent))
from config import CONNECTION_STRING


# Azure SQL transient error codes — safe to retry
TRANSIENT_ERRORS = {40613, 40197, 40501, 49918, 49919, 49920, 4060}
MAX_RETRIES = 3
RETRY_DELAY = 5  # seconds


@contextmanager
def get_connection():
    """Context manager for Azure SQL connections with retry."""
    conn = None
    for attempt in range(1, MAX_RETRIES + 1):
        try:
            conn = pyodbc.connect(CONNECTION_STRING, timeout=30)
            yield conn
            conn.commit()
            return
        except pyodbc.Error as e:
            error_code = getattr(e, 'args', [None])[0] if e.args else None
            if isinstance(error_code, str) and error_code.isdigit():
                error_code = int(error_code)

            if error_code in TRANSIENT_ERRORS and attempt < MAX_RETRIES:
                print(f"  Transient error (attempt {attempt}/{MAX_RETRIES}), retrying in {RETRY_DELAY}s...")
                time.sleep(RETRY_DELAY)
            else:
                raise
        finally:
            if conn:
                conn.close()


def execute_sql_file(filepath, split_on_go=True):
    """Execute a .sql file against Azure SQL. Splits on GO batches."""
    path = Path(filepath)
    if not path.exists():
        raise FileNotFoundError(f"SQL file not found: {path}")

    sql = path.read_text(encoding="utf-8")

    if split_on_go:
        # Split on GO statements (must be on their own line)
        import re
        batches = re.split(r'^\s*GO\s*$', sql, flags=re.MULTILINE | re.IGNORECASE)
    else:
        batches = [sql]

    with get_connection() as conn:
        cursor = conn.cursor()
        for i, batch in enumerate(batches):
            batch = batch.strip()
            if batch:
                try:
                    cursor.execute(batch)
                except pyodbc.Error as e:
                    print(f"  Error in batch {i+1}: {e}")
                    raise
        conn.commit()


def batch_insert(table, columns, rows, batch_size=500):
    """
    Bulk insert rows into a table using fast_executemany.
    columns: list of column names
    rows: list of tuples
    """
    if not rows:
        return 0

    placeholders = ",".join(["?"] * len(columns))
    col_names = ",".join(columns)
    sql = f"INSERT INTO {table} ({col_names}) VALUES ({placeholders})"

    total = 0
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.fast_executemany = True

        for i in range(0, len(rows), batch_size):
            batch = rows[i:i + batch_size]
            cursor.executemany(sql, batch)
            total += len(batch)

        conn.commit()

    return total


def execute_query(sql, params=None):
    """Execute a query and return results as list of dicts."""
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.execute(sql, params or [])
        columns = [desc[0] for desc in cursor.description]
        return [dict(zip(columns, row)) for row in cursor.fetchall()]


def execute_nonquery(sql, params=None):
    """Execute a non-query statement (INSERT, UPDATE, DELETE, DDL)."""
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.execute(sql, params or [])
        rowcount = cursor.rowcount
        conn.commit()
        return rowcount