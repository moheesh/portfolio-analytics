"""
Data validation utilities — CUSIP check digit, data quality checks.
"""


def validate_cusip(cusip):
    """Validate CUSIP check digit using Luhn algorithm. Returns True if valid."""
    if not cusip or len(cusip) != 9:
        return False
    try:
        total = 0
        for i, c in enumerate(cusip[:8]):
            v = int(c) if c.isdigit() else ord(c.upper()) - 55
            if i % 2 == 1:
                v *= 2
            total += v // 10 + v % 10
        expected = str((10 - (total % 10)) % 10)
        return cusip[8] == expected
    except (ValueError, IndexError):
        return False


def validate_rate(value, min_val=0, max_val=20):
    """Check if a rate value is within expected bounds."""
    try:
        v = float(value)
        return min_val <= v <= max_val
    except (ValueError, TypeError):
        return False


def validate_date(value):
    """Check if a string can be parsed as a date."""
    from datetime import datetime
    for fmt in ("%Y-%m-%d", "%m/%d/%Y", "%m/%d/%y"):
        try:
            datetime.strptime(str(value).strip(), fmt)
            return True
        except ValueError:
            continue
    return False