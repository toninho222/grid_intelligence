import argparse

from databricks.sdk.runtime import spark

from grid_intelligence import smart_claims


def main():
    parser = argparse.ArgumentParser(
        description="Ingestão Bronze completa do projeto smart_claims no Databricks.",
    )
    parser.add_argument("--catalog", default="smart_claims_dev")
    parser.add_argument("--schema", default="01_bronze")
    parser.add_argument("--landing-schema", default="00_landing")
    parser.add_argument("--volume", default="sql_server")
    args = parser.parse_args()

    spark.sql(f"USE CATALOG {args.catalog}")
    spark.sql(f"USE SCHEMA {args.schema}")

    counts = smart_claims.ingest_all_bronze(
        catalog=args.catalog,
        landing_schema=args.landing_schema,
        volume=args.volume,
        bronze_schema=args.schema,
    )
    print("Resumo da ingestão Bronze:", counts)


if __name__ == "__main__":
    main()
