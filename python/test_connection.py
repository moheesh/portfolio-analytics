"""Quick test — verifies Azure SQL connection is working."""

import sys
from pathlib import Path
sys.path.append(str(Path(__file__).resolve().parent))

from utils.db import get_connection

print("Testing Azure SQL connection...")
try:
    with get_connection() as conn:
        cursor = conn.cursor()
        cursor.execute("SELECT @@VERSION")
        row = cursor.fetchone()
        print(f"Connected successfully!\n")
        print(f"Server version:\n{row[0]}")
        print(f"\nYou're ready to deploy the schema.")
except Exception as e:
    print(f"Connection failed: {e}")
    print(f"\nCheck your .env file and Azure firewall rules.")