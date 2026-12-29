import argparse

from databricks.sdk.runtime import spark

from grid_intelligence import smart_claims

def main():
    parser = argparse.ArgumentParser(
        description="Pipeline smart_claims: Bronze via Python, Silver/Gold via arquivo SQL.",
    )
    parser.add_argument("--catalog", default="smart_claims_dev")
    parser.add_argument("--schema", default="01_bronze")
    parser.add_argument("--landing-schema", default="00_landing")
    parser.add_argument("--volume", default="sql_server")
    parser.add_argument(
        "--sql-file",
        default=None,
        help="Arquivo SQL do pacote a executar (ex.: 02_transform_silver.sql). "
        "Sem ele, roda a ingestao Bronze.",
    )
    args = parser.parse_args()

    spark.sql(f"USE CATALOG {args.catalog}")

    if args.sql_file:
        smart_claims.execute_sql_file(args.sql_file)
    else:
        spark.sql(f"USE SCHEMA {args.schema}")
        counts = smart_claims.ingest_all_bronze(
            catalog=args.catalog,
            landing_schema=args.landing_schema,
            volume=args.volume,
            bronze_schema=args.schema,
        )
        print("Resumo da ingestao Bronze:", counts)

if __name__ == "__main__":
    main()