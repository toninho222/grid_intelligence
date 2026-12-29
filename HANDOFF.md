# HANDOFF — `grid_intelligence` (`smart_claims_dev`)

> Estado do repositório em 2026-12-29 (branch `main`, sincronizada com `origin/main`, último commit `8d0ccd6`).

## Já feito

- **Bronze (commit `61fa1f1`)**
  - Ingestão completa de `/Volumes/smart_claims_dev/00_landing/sql_server/{claims,customers,policies}.csv` para `smart_claims_dev.01_bronze.{claims,customers,policies}` com `_ingested_at` e `_source_file`.
  - Código: `src/grid_intelligence/smart_claims.py`, `src/grid_intelligence/main.py`, `src/grid_intelligence/sql/01_ingest_bronze.sql`.
- **Silver e Gold (commit `5c7f33f`, push em `origin/main`)**
  - `src/grid_intelligence/sql/02_transform_silver.sql` gera `smart_claims_dev.02_silver.{customers,policies,claims}` com casts explícitos, `TRY_TO_DATE`/`TRY_CAST`, padronização (`TRIM`, `INITCAP`, `UPPER`), split de `name` em `first_name`/`last_name`, filtros de sanidade (`incident_hour` 0–23, `age` 16–110, `license_issue_date` entre `1950-01-01` e hoje), deduplicação por chave (`ROW_NUMBER` por `_ingested_at DESC`) e `_silver_processed_at`.
  - `src/grid_intelligence/sql/03_transform_gold.sql` gera o Star Schema (`dim_date`, `dim_customer`, `dim_policy`, `fact_claims`), marts (`agg_claims_monthly`, `agg_portfolio_loss_ratio`) e OBT (`obt_claims_analytics`) com constraints PK/FK informacionais (`NOT ENFORCED`).
  - `scripts/check_claims.py` e `README.md` atualizados para contemplar `01_bronze`, `02_silver` e `03_gold`.
- **Orquestração e empacotamento (commit `8d0ccd6`, push em `origin/main`)**
  - SQLs movidos de `src/sql/` para `src/grid_intelligence/sql/` para viajarem dentro do wheel.
  - `src/grid_intelligence/main.py` ganhou o parâmetro `--sql-file`: sem ele executa a ingestão Bronze via Python; com ele executa o arquivo SQL via `smart_claims.execute_sql_file`.
  - Job serverless em `resources/smart_claims_job.job.yml` (ainda chamado `smart_claims_bronze_job`, `STANDARD`, `environment_version: "4"`, execução diária) agora encadeia 3 tasks em fila: `ingest_bronze -> transform_silver -> transform_gold`.
  - Run completo do Job executado com sucesso em 2026-12-29 e contagens conferidas via `scripts/check_claims.py`.

## Contagens validadas

- **Bronze (`01_bronze`)**: `claims` 12991, `customers` 7061, `policies` 12237.
- **Silver (`02_silver`)**: `claims` 12991, `customers` 7061, `policies` 12236 (1 `POLICY_NO` duplicado na bronze removido pela deduplicação).
- **Gold (`03_gold`)**: `dim_date` 3287, `dim_customer` 7061, `dim_policy` 12236, `fact_claims` 12991, `agg_claims_monthly` 3713, `agg_portfolio_loss_ratio` 38, `obt_claims_analytics` 12991.

## Pendente

- Atualizar `README.md` (ainda referencia os caminhos antigos `src/sql/`).
- Corrigir typo no comentário da linha 3 de `src/grid_intelligence/sql/02_transform_silver.sql` (`` `02_silver`.`.{claims, customers, policies} ``).
- Adicionar `CREATE SCHEMA IF NOT EXISTS` na Silver (`02_transform_silver.sql`).
- Renomear o Job em `resources/smart_claims_job.job.yml` (ainda se chama `smart_claims_bronze_job`).
- Separar o catalog do target `prod` em `databricks.yml` (hoje `prod` aponta para `smart_claims_dev`).
- Remover `src/grid_intelligence/taxis.py` caso seja resíduo do template.
- Parametrizar o catalog nos SQLs da Silver e Gold (hoje `smart_claims_dev` está fixo no código).

## Decisões tomadas

- **Stack**: Databricks DABs (`databricks.yml`), `uv` (wheel), compute serverless (`STANDARD`, env v4).
- **Auth local**: profile do Databricks CLI (`dbc-07029219-f26e`, warehouse `2a54e35ca08d0215`), sem tokens no código.
- **Arquitetura medalhão** em `smart_claims_dev`: `00_landing.sql_server` → `01_bronze` → `02_silver` → `03_gold`.
- **SQLs dentro do pacote**: arquivos SQL ficam em `src/grid_intelligence/sql/` para serem empacotados no wheel e executados via `smart_claims.execute_sql_file` (`main.py --sql-file`).
- **Bronze**: carga completa (`CREATE OR REPLACE TABLE`), sem `LIMIT`, com auditoria.
- **Silver**: tipagem forte, valor impossível vira `NULL`, deduplicação pela chave de negócio.
- **Gold (`03_transform_gold.sql`)**: Star Schema (`dim_date`, `dim_customer`, `dim_policy`, `fact_claims`), marts (`agg_claims_monthly`, `agg_portfolio_loss_ratio`) e OBT (`obt_claims_analytics`); `loss_ratio_pct` considera apenas `premium > 0`; constraints PK/FK como `NOT ENFORCED`; tratamento defensivo para string `'Null'` vinda do `INITCAP`.

## Próximos passos (em ordem)

1. Corrigir o typo na linha 3 e adicionar `CREATE SCHEMA IF NOT EXISTS` em `src/grid_intelligence/sql/02_transform_silver.sql`.
2. Atualizar `README.md` com os novos caminhos `src/grid_intelligence/sql/` e remover `src/grid_intelligence/taxis.py` se confirmado como resíduo.
3. Renomear o Job em `resources/smart_claims_job.job.yml` (de `smart_claims_bronze_job` para um nome do pipeline completo).
4. Parametrizar o catalog nos SQLs da Silver/Gold e separar o catalog de `prod` em `databricks.yml`.
5. Validar e republicar o bundle (`databricks bundle validate` / `deploy`).
