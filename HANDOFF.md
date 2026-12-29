# HANDOFF — `grid_intelligence` (`smart_claims_dev`)

> Estado do repositório em 2026-12-29 (branch atual, último commit `61fa1f1`).

## Já feito

- **Bronze (commit `61fa1f1`)**
  - Ingestão completa de `/Volumes/smart_claims_dev/00_landing/sql_server/{claims,customers,policies}.csv` para `smart_claims_dev.01_bronze.{claims,customers,policies}` com `_ingested_at` e `_source_file`.
  - Código: `src/grid_intelligence/smart_claims.py`, `src/grid_intelligence/main.py`, `src/sql/01_ingest_bronze.sql`.
  - Job serverless `smart_claims_bronze_job` definido em `resources/smart_claims_job.job.yml` (execução diária, `STANDARD`, `environment_version: "4"`).
- **Silver (não commitado)**
  - `src/sql/02_transform_silver.sql` criado para gerar `smart_claims_dev.02_silver.{customers,policies,claims}`.
  - Regras aplicadas: casts explícitos, `TRY_TO_DATE`/`TRY_CAST`, padronização (`TRIM`, `INITCAP`, `UPPER`), split de `name` em `first_name`/`last_name`, filtros de sanidade (`incident_hour` 0–23, `age` 16–110, `license_issue_date` entre `1950-01-01` e hoje), deduplicação por chave (`ROW_NUMBER` por `_ingested_at DESC`) e `_silver_processed_at`.
- **Apoio / rascunho (não commitados)**
  - `scripts/check_claims.py` e `README.md` atualizados para contemplar `01_bronze`, `02_silver` e `03_gold`.
  - Rascunho de `src/sql/03_transform_gold.sql` já escrito (Star Schema + 2 marts + OBT + constraints PK/FK informacionais).

## Pendente

- **Validação de contagem da Silver**: confirmar execução e conferir linhas de `02_silver.{claims,customers,policies}` frente à Bronze (e checar nulos/duplicatas/`'null'` literal).
- **Definição das colunas da Gold**: revisar e fechar o contrato final de colunas/tabelas em `src/sql/03_transform_gold.sql`.
- **Orquestração**: incluir Silver e Gold como tasks no bundle (`resources/smart_claims_job.job.yml` hoje roda apenas `ingest_bronze`).
- **Git**: commitar arquivos modificados/novos (`README.md`, `scripts/check_claims.py`, `src/sql/02_transform_silver.sql`, `src/sql/03_transform_gold.sql`, `HANDOFF.md`).

## Decisões tomadas

- **Stack**: Databricks DABs (`databricks.yml`), `uv` (wheel), compute serverless (`STANDARD`, env v4).
- **Auth local**: profile do Databricks CLI (`dbc-07029219-f26e`, warehouse `2a54e35ca08d0215`), sem tokens no código.
- **Arquitetura medalhão** em `smart_claims_dev`: `00_landing.sql_server` → `01_bronze` → `02_silver` → `03_gold`.
- **Bronze**: carga completa (`CREATE OR REPLACE TABLE`), sem `LIMIT`, com auditoria.
- **Silver**: tipagem forte, valor impossível vira `NULL`, deduplicação pela chave de negócio.
- **Rascunho Gold (`03_transform_gold.sql`)**: Star Schema (`dim_date`, `dim_customer`, `dim_policy`, `fact_claims`), marts (`agg_claims_monthly`, `agg_portfolio_loss_ratio`) e OBT (`obt_claims_analytics`); `loss_ratio_pct` considera apenas `premium > 0`; constraints PK/FK como `NOT ENFORCED`; tratamento defensivo para string `'Null'` vinda do `INITCAP`.

## Próximos passos (em ordem)

1. Executar `src/sql/02_transform_silver.sql` (se ainda não rodou) e validar contagens com `uv run python scripts/check_claims.py`.
2. Ajustar `02_transform_silver.sql` se encontrar `'null'`/`'Null'` literal em colunas de texto além de `date_of_birth` (e corrigir typo no comentário da linha 3).
3. Revisar e definir as colunas/tabelas finais da Gold em `src/sql/03_transform_gold.sql`.
4. Executar a Gold no Databricks e validar contagens via `uv run python scripts/check_claims.py`.
5. Adicionar tasks de Silver e Gold em `resources/smart_claims_job.job.yml` e rodar `databricks bundle validate -t dev --profile dbc-07029219-f26e` / `deploy`.
6. Commitar todas as alterações pendentes.
