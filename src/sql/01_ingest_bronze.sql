-- Ingestão completa da camada Bronze (smart_claims_dev)
-- Origem: /Volumes/smart_claims_dev/00_landing/sql_server/
-- Destino: smart_claims_dev.01_bronze.{claims, customers, policies}
-- Observação: sem LIMIT 10 e com colunas de auditoria (_ingested_at, _source_file).

CREATE OR REPLACE TABLE smart_claims_dev.01_bronze.claims AS
SELECT
  *,
  current_timestamp() AS _ingested_at,
  _metadata.file_path AS _source_file
FROM read_files(
  '/Volumes/smart_claims_dev/00_landing/sql_server/claims.csv',
  format => 'csv',
  header => true
);

CREATE OR REPLACE TABLE smart_claims_dev.01_bronze.customers AS
SELECT
  *,
  current_timestamp() AS _ingested_at,
  _metadata.file_path AS _source_file
FROM read_files(
  '/Volumes/smart_claims_dev/00_landing/sql_server/customers.csv',
  format => 'csv',
  header => true
);

CREATE OR REPLACE TABLE smart_claims_dev.01_bronze.policies AS
SELECT
  *,
  current_timestamp() AS _ingested_at,
  _metadata.file_path AS _source_file
FROM read_files(
  '/Volumes/smart_claims_dev/00_landing/sql_server/policies.csv',
  format => 'csv',
  header => true
);
