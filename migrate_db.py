import pandas as pd
from sqlalchemy import create_engine, text

# 🚨 1. Paste your Render External URL here
RENDER_URL = "postgresql+psycopg2://handytalk_db_user:ImHfFdB23f3L4LWFHF9wZhLBgLXd7iTw@dpg-dbl9ngrncjis73d73hv0-a.singapore-postgres.render.com/handytalk_db"
# 🚨 2. Paste your Neon Connection String here (Ensure it ends with ?sslmode=require)
NEON_URL = "postgresql+psycopg2://neondb_owner:npg_Xo3aGk1yefJR@ep-orange-lab-bcpxv0ce-pooler.c-16.us-east-1.aws.neon.tech/neondb?sslmode=require&channel_binding=require"
def migrate_data():
    print("Connecting to Render and Neon databases...")
    
    try:
        render_engine = create_engine(RENDER_URL)
        neon_engine = create_engine(NEON_URL)
    except Exception as e:
        print(f"❌ Connection Error: {e}")
        return

    tables = ["users", "contacts", "chat_history"] 

    for table in tables:
        try:
            print(f"⏳ Copying {table}...")
            
            # Read data from Render
            df = pd.read_sql(f"SELECT * FROM {table}", render_engine)
            
            # Write data to Neon
            df.to_sql(table, neon_engine, if_exists='append', index=False)
            
            print(f"✅ Successfully copied {len(df)} rows from {table}")
        except Exception as e:
            # If table is empty or doesn't exist, it will just skip
            print(f"⚠️ Skipped {table}: {e}")

if __name__ == "__main__":
    migrate_data()