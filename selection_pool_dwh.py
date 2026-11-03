import os
import re
import pandas as pd
import redshift_connector
from dotenv import load_dotenv

def clean_column_name(col_name):
    """Cleans column names to strictly comply with Redshift identifier rules."""
    name = str(col_name).strip().lower()
    # Replace any non-alphanumeric character with an underscore
    name = re.sub(r'[^a-z0-9]', '_', name)
    # Deduplicate consecutive underscores
    name = re.sub(r'_+', '_', name)
    # Strip leading/trailing underscores
    name = name.strip('_')
    # If the column starts with a number, prepend 'col_' so Redshift accepts it
    if name and name[0].isdigit():
        name = 'col_' + name
    return name

# ---------------------------------------------------------
# 1. Extract and Clean Data from Excel
# ---------------------------------------------------------
excel_file = "/Users/mohitsinha/Downloads/Pool selection 310 oktober 2026.xlsx"
target_tab = "selection pool"

df = pd.read_excel(excel_file, sheet_name=target_tab)

# Apply the strict Redshift cleaning function to all columns
df.columns = [clean_column_name(c) for c in df.columns]

# Ensure all columns are strings to prevent Redshift schema type clashes
df = df.astype(str)

# ---------------------------------------------------------
# 2. Connect to Redshift
# ---------------------------------------------------------
load_dotenv("db.env")

conn = redshift_connector.connect(
    host=os.getenv("REDSHIFT_HOST"),
    port=int(os.getenv("REDSHIFT_PORT", "5439")),
    database=os.getenv("REDSHIFT_DB"),
    user=os.getenv("REDSHIFT_USER"),
    password=os.getenv("REDSHIFT_PASSWORD")
)
conn.autocommit = True  
cursor = conn.cursor()

# ---------------------------------------------------------
# 3. Create Table and Load Data
# ---------------------------------------------------------
target_table = "credit_risk_playground.stg_pool_selection"

# Dynamically generate the CREATE TABLE statement
columns_def = ",\n    ".join([f"{col} VARCHAR(MAX)" for col in df.columns])

create_table_sql = f"""
CREATE TABLE {target_table} (
    {columns_def}
)
"""

cursor.execute(f"DROP TABLE IF EXISTS {target_table}")
cursor.execute(create_table_sql)

# Use native bulk writing method
cursor.write_dataframe(df, target_table)

print(f"✅ Successfully extracted, cleaned, and loaded {len(df)} rows into {target_table}.")