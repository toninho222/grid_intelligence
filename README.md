# grid_intelligence (Projeto `smart_claims_dev`)

Projeto Databricks (Declarative Automation Bundle) configurado para Windows, VS Code / Antigravity IDE e `uv`, conectado ao profile `dbc-07029219-f26e`.

## Estrutura

* `src/grid_intelligence/`: Pacote Python usado pelo job serverless no Databricks.
  * `smart_claims.py`: Ingestão completa dos CSVs do Volume para `smart_claims_dev.01_bronze`.
  * `main.py`: Entrypoint do wheel (`main`) chamado pelo job.
* `src/sql/01_ingest_bronze.sql`: Versão SQL da ingestão Bronze completa (com `_ingested_at` e `_source_file`).
* `src/sql/02_transform_silver.sql`: Transformação SQL da camada Silver (`02_silver.{claims, customers, policies}`).
* `src/sql/03_transform_gold.sql`: Transformação SQL da camada Gold (Star Schema, marts agregados e OBT em `03_gold`).
* `scripts/check_claims.py`: Script local para consultar a contagem de linhas no SQL Warehouse via profile do CLI.
* `resources/smart_claims_job.job.yml`: Definição do Lakeflow Job serverless (`smart_claims_bronze_job`).
* `tests/`: Testes unitários (`pytest`).
* `fixtures/`: Arquivos CSV/JSON para testes.

## Como rodar no dia a dia

1. **Abrir esta pasta (`grid_intelligence/`)** no VS Code ou Antigravity IDE.
2. **Sincronizar dependências (se mudar `pyproject.toml`):**
   ```powershell
   uv sync --dev
   ```
3. **Conferir tabelas via SQL Warehouse (usando seu profile do CLI):**
   ```powershell
   uv run python scripts/check_claims.py
   ```
4. **Validar, publicar e executar o bundle:**
   ```powershell
   databricks bundle validate -t dev --profile dbc-07029219-f26e
   databricks bundle deploy -t dev --profile dbc-07029219-f26e
   databricks bundle run smart_claims_bronze_job -t dev --profile dbc-07029219-f26e
   ```
5. **Linting / qualidade de código:**
   ```powershell
   uv run ruff check src scripts
   ```

## Catálogo e Volumes (`smart_claims_dev`)

* Volume de origem: `/Volumes/smart_claims_dev/00_landing/sql_server/` (`claims.csv`, `customers.csv`, `policies.csv`)
* Tabelas Bronze: `smart_claims_dev.01_bronze.{claims, customers, policies}`
* Tabelas Silver: `smart_claims_dev.02_silver.{claims, customers, policies}`
* Tabelas Gold: `smart_claims_dev.03_gold.{dim_date, dim_customer, dim_policy, fact_claims, agg_claims_monthly, agg_portfolio_loss_ratio, obt_claims_analytics}`
* Notebooks organizados no Workspace, na pasta `smart_claims/` do usuário.

