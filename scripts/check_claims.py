"""Script local de verificação das tabelas do projeto smart_claims via SQL Warehouse.

Usa o profile configurado no Databricks CLI (padrão: dbc-07029219-f26e)
por meio do `databricks.sdk.core.Config`, sem tokens no código.
"""

import os

from databricks import sql
from databricks.sdk.core import Config
from databricks.sql.exc import ServerOperationError

PROFILE = os.getenv("DATABRICKS_CONFIG_PROFILE", "dbc-07029219-f26e")
WAREHOUSE_ID = os.getenv("DATABRICKS_WAREHOUSE_ID", "2a54e35ca08d0215")
CATALOG = os.getenv("DATABRICKS_CATALOG", "smart_claims_dev")
TABLES_BY_SCHEMA = {
    "01_bronze": ("claims", "customers", "policies"),
    "02_silver": ("claims", "customers", "policies"),
    "03_gold": (
        "dim_date",
        "dim_customer",
        "dim_policy",
        "fact_claims",
        "agg_claims_monthly",
        "agg_portfolio_loss_ratio",
        "obt_claims_analytics",
    ),
}


def main() -> None:
    cfg = Config(profile=PROFILE)
    server_hostname = cfg.host.removeprefix("https://").rstrip("/")
    http_path = f"/sql/1.0/warehouses/{WAREHOUSE_ID}"

    print(f"Conectando ao workspace {server_hostname} (profile={PROFILE})...")
    with (
        sql.connect(
            server_hostname=server_hostname,
            http_path=http_path,
            credentials_provider=lambda: cfg.authenticate,
        ) as conn,
        conn.cursor() as cursor,
    ):
        for schema, tables in TABLES_BY_SCHEMA.items():
            for table in tables:
                fqn = f"{CATALOG}.`{schema}`.{table}"
                try:
                    cursor.execute(f"SELECT COUNT(*) FROM {fqn}")
                    count = cursor.fetchone()[0]
                    print(f"[OK] {CATALOG}.{schema}.{table}: {count} linhas")
                except ServerOperationError:
                    print(f"[--] {CATALOG}.{schema}.{table}: não encontrada")


if __name__ == "__main__":
    main()
