from databricks import sql
import pandas as pd

conn = sql.connect(
    server_hostname="dbc-07029219-f26e.cloud.databricks.com",
    http_path="/sql/1.0/warehouses/2a54e35ca08d0215",
    profile="grid_intelligence"
)

print("Procurando tabela claims...")

# Testa nos 3 schemas principais
for schema in ["01_bronze", "02_silver", "03_gold"]:
    try:
        print(f"\n=== TESTANDO smart_claims_dev.{schema}.claims ===")
        df = pd.read_sql(f"SELECT * FROM smart_claims_dev.{schema}.claims LIMIT 5", conn)
        print("ACHEI!!!")
        print(df)
        break
    except Exception as e:
        print(f"Não está em {schema}")

conn.close()