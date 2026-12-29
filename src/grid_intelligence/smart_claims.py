"""Módulo de ingestão e verificação da camada Bronze do projeto smart_claims."""

from databricks.sdk.runtime import spark

BRONZE_TABLES = ("claims", "customers", "policies")


def ingest_bronze_table(
    catalog: str,
    landing_schema: str,
    volume: str,
    bronze_schema: str,
    table_name: str,
) -> int:
    """Ingere um CSV do Volume Unity Catalog para uma tabela Delta Bronze completa."""
    volume_path = f"/Volumes/{catalog}/{landing_schema}/{volume}/{table_name}.csv"
    target_table = f"{catalog}.{bronze_schema}.{table_name}"

    spark.sql(f"""
        CREATE OR REPLACE TABLE {target_table} AS
        SELECT
            *,
            current_timestamp() AS _ingested_at,
            _metadata.file_path AS _source_file
        FROM read_files(
            '{volume_path}',
            format => 'csv',
            header => true
        )
    """)

    row_count = spark.table(target_table).count()
    print(f"[OK] {target_table}: {row_count} linhas carregadas de {volume_path}")
    return row_count


def ingest_all_bronze(
    catalog: str = "smart_claims_dev",
    landing_schema: str = "00_landing",
    volume: str = "sql_server",
    bronze_schema: str = "01_bronze",
) -> dict[str, int]:
    """Recarrega todas as tabelas Bronze configuradas a partir do Volume de landing."""
    counts: dict[str, int] = {}
    for table_name in BRONZE_TABLES:
        counts[table_name] = ingest_bronze_table(
            catalog=catalog,
            landing_schema=landing_schema,
            volume=volume,
            bronze_schema=bronze_schema,
            table_name=table_name,
        )
    return counts
    

def execute_sql_file(file_name: str) -> int:
    """Executa, em ordem, todas as consultas de um arquivo SQL do pacote."""
    from importlib import resources

    sql_text = (
        resources.files("grid_intelligence")
        .joinpath("sql", file_name)
        .read_text(encoding="utf-8")
    )

    statements = [s.strip() for s in sql_text.split(";\n") if s.strip()]
    for i, statement in enumerate(statements, start=1):
        first_line = statement.splitlines()[0][:80]
        print(f"[{i}/{len(statements)}] {first_line}...")
        spark.sql(statement)

    print(f"[OK] {file_name}: {len(statements)} consultas executadas")
    return len(statements)