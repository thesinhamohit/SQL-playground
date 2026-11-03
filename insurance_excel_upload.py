import os
import pandas as pd
import redshift_connector
from dotenv import load_dotenv

# ---------------------------------------------------------
# 1. Extract and Clean Data from Excel
# ---------------------------------------------------------
excel_file = "/Users/mohitsinha/Downloads/Building insurance samples clean.xlsx"
xls = pd.ExcelFile(excel_file)
master_list = []

for tab in xls.sheet_names:
    df = pd.read_excel(xls, sheet_name=tab)
    df.columns = [str(c).strip().lower() for c in df.columns]
    
    nr_pers_col = next((c for c in df.columns if 'nr_pers' in c), None)
    provided_col = next((c for c in df.columns if 'provided' in c), None)
    
    if nr_pers_col and provided_col:
        df_clean = df[[nr_pers_col, provided_col]].copy()
        df_clean = df_clean.rename(columns={nr_pers_col: 'nr_pers', provided_col: 'provided'})
        df_clean['as_of_date'] = tab
        master_list.append(df_clean)

final_df = pd.concat(master_list, ignore_index=True)

# --- Regex Date Parsing Logic ---
pattern = r'(?i)(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{2})'
extracted = final_df['as_of_date'].str.extract(pattern)
clean_date_strs = extracted[0].str.title() + " " + extracted[1]
parsed_dates = pd.to_datetime(clean_date_strs, format='%B %y', errors='coerce')
eom_dates = parsed_dates.dt.to_period('M').dt.to_timestamp(how='end').dt.strftime('%Y-%m-%d')
final_df['as_of_date'] = eom_dates.fillna(final_df['as_of_date'])

# --- NEW: Dynamic Snapshot Date Logic (Ongoing Run) ---
# Automatically gets today's date
today = pd.Timestamp.today()
# Subtract 3 months and get the end of that month
ss_date = (today - pd.DateOffset(months=3)).to_period('M').to_timestamp(how='end').strftime('%Y-%m-%d')

# Filter records: keep only rows where as_of_date <= ss_date
final_df = final_df[final_df['as_of_date'] <= ss_date].copy()
final_df['ss_date'] = ss_date

# --- Column Reordering ---
final_df = final_df[['ss_date', 'as_of_date', 'nr_pers', 'provided']]
final_df = final_df.astype(str)

final_df['nr_pers'] = final_df['nr_pers'].str.replace(r'\.0$', '', regex=True)
final_df['nr_pers'] = final_df['nr_pers'].str.replace('.', '', regex=False)

# ---------------------------------------------------------
# 2. Connect to Redshift
# ---------------------------------------------------------
load_dotenv("db.env")
conn = redshift_connector.connect(
    host=os.getenv("REDSHIFT_HOST"), port=int(os.getenv("REDSHIFT_PORT", "5439")),
    database=os.getenv("REDSHIFT_DB"), user=os.getenv("REDSHIFT_USER"), password=os.getenv("REDSHIFT_PASSWORD")
)
conn.autocommit = True  
cursor = conn.cursor()

# ---------------------------------------------------------
# 3. Load Data (APPEND)
# ---------------------------------------------------------
target_table = "credit_risk_playground.mrt_insurance_flag"

# Removed the DROP and CREATE TABLE commands. 
# cursor.write_dataframe() directly appends new rows into the existing table schema.
cursor.write_dataframe(final_df, target_table)

print(f"✅ ONGOING: Successfully appended {len(final_df)} rows for new snapshot {ss_date}.")