-- Transformação Gold (smart_claims_dev)
-- Origem: smart_claims_dev.`02_silver`.{claims, customers, policies}
-- Destino: smart_claims_dev.`03_gold` (Star Schema + Marts Analíticos + OBT)
--
-- Modelo:
--   Dimensões:
--     - dim_date                 (calendário 2014-2022)
--     - dim_customer             (clientes + métricas de portfólio)
--     - dim_policy               (apólices + flags de validação)
--   Fato:
--     - fact_claims              (grão: 1 sinistro, com FKs e flags de risco/DQ)
--   Marts & Consumo Analítico:
--     - agg_claims_monthly       (série temporal mensal por tipo, severidade e borough)
--     - agg_portfolio_loss_ratio (sinistralidade / loss ratio por borough, tipo e produto)
--     - obt_claims_analytics     (One Big Table desnormalizada para BI / Genie / ML)

USE CATALOG smart_claims_dev;
CREATE SCHEMA IF NOT EXISTS smart_claims_dev.`03_gold`
COMMENT 'Camada Gold - dados agregados e modelados para consumo final';

-- =============================================================================
-- 1. DIM_DATE — Dimensão Calendário (2014-01-01 a 2022-12-31)
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.dim_date
COMMENT 'Dimensão calendário cobrindo o intervalo completo de apólices e sinistros (2014-2022).'
AS
SELECT
  CAST(DATE_FORMAT(full_date, 'yyyyMMdd') AS INT) AS date_key,
  full_date,
  YEAR(full_date) AS year,
  QUARTER(full_date) AS quarter,
  CONCAT(YEAR(full_date), '-Q', QUARTER(full_date)) AS quarter_label,
  MONTH(full_date) AS month,
  DATE_FORMAT(full_date, 'MMMM') AS month_name,
  DATE_FORMAT(full_date, 'yyyy-MM') AS year_month,
  DAY(full_date) AS day_of_month,
  DAYOFWEEK(full_date) AS day_of_week,
  DATE_FORMAT(full_date, 'EEEE') AS day_name,
  DAYOFWEEK(full_date) IN (1, 7) AS is_weekend
FROM (
  SELECT EXPLODE(SEQUENCE(DATE '2014-01-01', DATE '2022-12-31', INTERVAL 1 DAY)) AS full_date
);

-- =============================================================================
-- 2. DIM_POLICY — Dimensão de Apólices
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.dim_policy
COMMENT 'Dimensão de apólices (grão: policy_no), com atributos do veículo e flags de qualidade.'
AS
SELECT
  p.policy_no,
  p.customer_id,
  p.policy_type,
  p.product,
  p.policy_issue_date,
  p.policy_effective_date,
  p.policy_expiry_date,
  DATEDIFF(p.policy_expiry_date, p.policy_effective_date) AS policy_duration_days,
  NULLIF(p.make, 'Null') AS make,
  NULLIF(p.model, 'Null') AS model,
  p.model_year,
  p.chassis_no,
  NULLIF(p.use_of_vehicle, 'Null') AS use_of_vehicle,
  p.sum_insured,
  p.premium,
  p.deductible,
  p.premium > 0 AS is_valid_premium,
  p.sum_insured >= 100 AS is_valid_sum_insured,
  current_timestamp() AS _gold_processed_at
FROM smart_claims_dev.`02_silver`.policies p;

-- =============================================================================
-- 3. DIM_CUSTOMER — Dimensão de Clientes enriquecida com resumo de portfólio
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.dim_customer
COMMENT 'Dimensão de clientes (grão: customer_id) enriquecida com resumo de apólices, sinistros e loss ratio.'
AS
WITH customer_policies AS (
  SELECT
    customer_id,
    COUNT(*) AS total_policies,
    SUM(CASE WHEN premium > 0 THEN premium ELSE CAST(0 AS DECIMAL(18,2)) END) AS total_valid_premium,
    SUM(premium) AS total_premium_raw,
    SUM(sum_insured) AS total_sum_insured
  FROM smart_claims_dev.`02_silver`.policies
  GROUP BY customer_id
),
customer_claims AS (
  SELECT
    p.customer_id,
    COUNT(cl.claim_no) AS total_claims,
    SUM(CASE WHEN cl.suspicious_activity THEN 1 ELSE 0 END) AS suspicious_claim_count,
    SUM(cl.total_amount) AS total_claim_amount,
    MIN(cl.incident_date) AS first_incident_date,
    MAX(cl.incident_date) AS last_incident_date
  FROM smart_claims_dev.`02_silver`.claims cl
  INNER JOIN smart_claims_dev.`02_silver`.policies p
    ON cl.policy_no = p.policy_no
  GROUP BY p.customer_id
)
SELECT
  c.customer_id,
  c.first_name,
  c.last_name,
  CONCAT(c.first_name, ' ', c.last_name) AS full_name,
  CASE
    WHEN c.date_of_birth BETWEEN DATE '1900-01-01' AND current_date() THEN c.date_of_birth
  END AS date_of_birth,
  c.date_of_birth IS NOT NULL
    AND (c.date_of_birth < DATE '1900-01-01' OR c.date_of_birth > current_date()) AS has_invalid_dob,
  NULLIF(c.borough, 'Null') AS borough,
  NULLIF(c.neighborhood, 'Null') AS neighborhood,
  c.zip_code,
  COALESCE(cp.total_policies, 0) AS total_policies,
  COALESCE(cp.total_policies, 0) > 0 AS has_policy,
  COALESCE(cp.total_valid_premium, CAST(0 AS DECIMAL(18,2))) AS total_valid_premium,
  COALESCE(cp.total_premium_raw, CAST(0 AS DECIMAL(18,2))) AS total_premium_raw,
  COALESCE(cp.total_sum_insured, CAST(0 AS DECIMAL(18,2))) AS total_sum_insured,
  COALESCE(cc.total_claims, 0) AS total_claims,
  COALESCE(cc.suspicious_claim_count, 0) AS suspicious_claim_count,
  COALESCE(cc.total_claim_amount, CAST(0 AS DECIMAL(18,2))) AS total_claim_amount,
  ROUND(TRY_DIVIDE(cc.total_claim_amount, cp.total_valid_premium) * 100, 2) AS customer_loss_ratio_pct,
  cc.first_incident_date,
  cc.last_incident_date,
  current_timestamp() AS _gold_processed_at
FROM smart_claims_dev.`02_silver`.customers c
LEFT JOIN customer_policies cp
  ON c.customer_id = cp.customer_id
LEFT JOIN customer_claims cc
  ON c.customer_id = cc.customer_id;

-- =============================================================================
-- 4. FACT_CLAIMS — Tabela Fato de Sinistros (grão: 1 sinistro)
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.fact_claims
COMMENT 'Tabela fato de sinistros (grão: claim_no) com chaves para dim_policy, dim_customer e dim_date, além de flags de risco e qualidade.'
AS
SELECT
  cl.claim_no,
  cl.policy_no,
  p.customer_id,
  CAST(DATE_FORMAT(cl.claim_date, 'yyyyMMdd') AS INT) AS claim_date_key,
  CAST(DATE_FORMAT(cl.incident_date, 'yyyyMMdd') AS INT) AS incident_date_key,
  cl.claim_date,
  cl.incident_date,
  cl.incident_hour,
  cl.claim_type,
  cl.severity,
  CASE cl.severity
    WHEN 'Trivial Damage' THEN 1
    WHEN 'Minor Damage' THEN 2
    WHEN 'Major Damage' THEN 3
    WHEN 'Total Loss' THEN 4
  END AS severity_rank,
  NULLIF(cl.collision_type, 'Null') AS collision_type,
  cl.number_of_vehicles_involved,
  cl.number_of_witnesses,
  cl.insured_relationship,
  cl.age,
  cl.months_as_customer,
  cl.license_issue_date,
  -- Métricas financeiras
  cl.injury_amount,
  cl.property_amount,
  cl.vehicle_amount,
  cl.total_amount,
  ROUND(TRY_DIVIDE(cl.total_amount, NULLIF(p.sum_insured, 0)) * 100, 2) AS claim_to_sum_insured_pct,
  -- Métricas temporais e flags de risco / fraude / qualidade
  DATEDIFF(cl.claim_date, cl.incident_date) AS days_to_report,
  cl.suspicious_activity AS is_suspicious,
  cl.claim_date < cl.incident_date AS is_claim_before_incident,
  cl.license_issue_date > cl.incident_date AS is_license_after_incident,
  (cl.incident_date < p.policy_effective_date OR cl.incident_date > p.policy_expiry_date) AS is_outside_policy_period,
  current_timestamp() AS _gold_processed_at
FROM smart_claims_dev.`02_silver`.claims cl
INNER JOIN smart_claims_dev.`02_silver`.policies p
  ON cl.policy_no = p.policy_no;

-- =============================================================================
-- 5. AGG_CLAIMS_MONTHLY — KPIs mensais de sinistros
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.agg_claims_monthly
COMMENT 'Agregação mensal de sinistros por borough, tipo de sinistro e severidade.'
AS
SELECT
  d.year AS incident_year,
  d.month AS incident_month,
  d.year_month AS incident_year_month,
  COALESCE(c.borough, 'Unknown') AS borough,
  f.claim_type,
  f.severity,
  COUNT(*) AS total_claims,
  SUM(CASE WHEN f.is_suspicious THEN 1 ELSE 0 END) AS suspicious_claims,
  ROUND(TRY_DIVIDE(SUM(CASE WHEN f.is_suspicious THEN 1 ELSE 0 END), COUNT(*)) * 100, 2) AS suspicious_rate_pct,
  SUM(CASE WHEN f.is_outside_policy_period THEN 1 ELSE 0 END) AS outside_policy_claims,
  COUNT(DISTINCT f.policy_no) AS distinct_policies,
  COUNT(DISTINCT f.customer_id) AS distinct_customers,
  SUM(f.injury_amount) AS total_injury_amount,
  SUM(f.property_amount) AS total_property_amount,
  SUM(f.vehicle_amount) AS total_vehicle_amount,
  SUM(f.total_amount) AS total_claim_amount,
  ROUND(AVG(f.total_amount), 2) AS avg_claim_amount,
  MAX(f.total_amount) AS max_claim_amount,
  ROUND(AVG(CASE WHEN NOT f.is_claim_before_incident THEN f.days_to_report END), 1) AS avg_valid_days_to_report,
  current_timestamp() AS _gold_processed_at
FROM smart_claims_dev.`03_gold`.fact_claims f
INNER JOIN smart_claims_dev.`03_gold`.dim_date d
  ON f.incident_date_key = d.date_key
LEFT JOIN smart_claims_dev.`03_gold`.dim_customer c
  ON f.customer_id = c.customer_id
GROUP BY
  d.year,
  d.month,
  d.year_month,
  COALESCE(c.borough, 'Unknown'),
  f.claim_type,
  f.severity;

-- =============================================================================
-- 6. AGG_PORTFOLIO_LOSS_RATIO — Sinistralidade por Borough, Tipo e Produto
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.agg_portfolio_loss_ratio
COMMENT 'Métricas de portfólio e sinistralidade (loss ratio) por borough, policy_type e product. Usa apenas prêmios positivos no cálculo de loss_ratio_pct.'
AS
WITH policy_metrics AS (
  SELECT
    COALESCE(c.borough, 'Unknown') AS borough,
    p.policy_type,
    p.product,
    COUNT(*) AS total_policies,
    SUM(CASE WHEN p.is_valid_premium THEN 1 ELSE 0 END) AS valid_premium_policies,
    COUNT(DISTINCT p.customer_id) AS distinct_customers,
    SUM(p.sum_insured) AS total_sum_insured,
    SUM(p.premium) AS total_premium_raw,
    SUM(CASE WHEN p.is_valid_premium THEN p.premium ELSE CAST(0 AS DECIMAL(18,2)) END) AS total_valid_premium,
    ROUND(AVG(p.deductible), 2) AS avg_deductible
  FROM smart_claims_dev.`03_gold`.dim_policy p
  LEFT JOIN smart_claims_dev.`03_gold`.dim_customer c
    ON p.customer_id = c.customer_id
  GROUP BY
    COALESCE(c.borough, 'Unknown'),
    p.policy_type,
    p.product
),
claim_metrics AS (
  SELECT
    COALESCE(c.borough, 'Unknown') AS borough,
    p.policy_type,
    p.product,
    COUNT(*) AS total_claims,
    SUM(CASE WHEN f.is_suspicious THEN 1 ELSE 0 END) AS suspicious_claims,
    SUM(CASE WHEN f.is_outside_policy_period THEN 1 ELSE 0 END) AS outside_policy_claims,
    SUM(f.total_amount) AS total_claim_amount,
    ROUND(AVG(f.total_amount), 2) AS avg_claim_amount
  FROM smart_claims_dev.`03_gold`.fact_claims f
  INNER JOIN smart_claims_dev.`03_gold`.dim_policy p
    ON f.policy_no = p.policy_no
  LEFT JOIN smart_claims_dev.`03_gold`.dim_customer c
    ON f.customer_id = c.customer_id
  GROUP BY
    COALESCE(c.borough, 'Unknown'),
    p.policy_type,
    p.product
)
SELECT
  pm.borough,
  pm.policy_type,
  pm.product,
  pm.total_policies,
  pm.valid_premium_policies,
  pm.distinct_customers,
  COALESCE(cm.total_claims, 0) AS total_claims,
  ROUND(TRY_DIVIDE(COALESCE(cm.total_claims, 0), pm.total_policies), 4) AS claims_per_policy,
  COALESCE(cm.suspicious_claims, 0) AS suspicious_claims,
  ROUND(TRY_DIVIDE(COALESCE(cm.suspicious_claims, 0), NULLIF(COALESCE(cm.total_claims, 0), 0)) * 100, 2) AS suspicious_rate_pct,
  COALESCE(cm.outside_policy_claims, 0) AS outside_policy_claims,
  pm.total_sum_insured,
  pm.total_premium_raw,
  pm.total_valid_premium,
  COALESCE(cm.total_claim_amount, CAST(0 AS DECIMAL(18,2))) AS total_claim_amount,
  ROUND(TRY_DIVIDE(COALESCE(cm.total_claim_amount, 0), NULLIF(pm.total_valid_premium, 0)) * 100, 2) AS loss_ratio_pct,
  pm.avg_deductible,
  cm.avg_claim_amount,
  current_timestamp() AS _gold_processed_at
FROM policy_metrics pm
LEFT JOIN claim_metrics cm
  ON pm.borough = cm.borough
 AND pm.policy_type = cm.policy_type
 AND pm.product = cm.product;

-- =============================================================================
-- 7. OBT_CLAIMS_ANALYTICS — One Big Table desnormalizada (BI / Genie / ML)
-- =============================================================================
CREATE OR REPLACE TABLE smart_claims_dev.`03_gold`.obt_claims_analytics
COMMENT 'Visão analítica desnormalizada (One Big Table) unindo sinistros, apólices, clientes e atributos de calendário. Ideal para dashboards AI/BI e Genie.'
AS
SELECT
  -- Chaves
  f.claim_no,
  f.policy_no,
  f.customer_id,
  -- Calendário do incidente
  f.incident_date,
  d.year AS incident_year,
  d.quarter AS incident_quarter,
  d.quarter_label AS incident_quarter_label,
  d.month AS incident_month,
  d.year_month AS incident_year_month,
  d.day_name AS incident_day_name,
  d.is_weekend AS is_incident_weekend,
  f.incident_hour,
  f.claim_date,
  f.days_to_report,
  -- Sinistro
  f.claim_type,
  f.severity,
  f.severity_rank,
  f.collision_type,
  f.number_of_vehicles_involved,
  f.number_of_witnesses,
  f.insured_relationship,
  f.age,
  f.months_as_customer,
  f.license_issue_date,
  -- Valores
  f.injury_amount,
  f.property_amount,
  f.vehicle_amount,
  f.total_amount,
  f.claim_to_sum_insured_pct,
  -- Flags de risco / qualidade
  f.is_suspicious,
  f.is_claim_before_incident,
  f.is_license_after_incident,
  f.is_outside_policy_period,
  -- Apólice e veículo
  p.policy_type,
  p.product,
  p.policy_issue_date,
  p.policy_effective_date,
  p.policy_expiry_date,
  p.policy_duration_days,
  p.make,
  p.model,
  p.model_year,
  p.use_of_vehicle,
  p.sum_insured,
  p.premium,
  p.deductible,
  p.is_valid_premium,
  p.is_valid_sum_insured,
  -- Cliente
  c.full_name AS customer_name,
  c.date_of_birth AS customer_dob,
  c.has_invalid_dob AS customer_has_invalid_dob,
  COALESCE(c.borough, 'Unknown') AS borough,
  COALESCE(c.neighborhood, 'Unknown') AS neighborhood,
  c.zip_code,
  current_timestamp() AS _gold_processed_at
FROM smart_claims_dev.`03_gold`.fact_claims f
INNER JOIN smart_claims_dev.`03_gold`.dim_date d
  ON f.incident_date_key = d.date_key
INNER JOIN smart_claims_dev.`03_gold`.dim_policy p
  ON f.policy_no = p.policy_no
LEFT JOIN smart_claims_dev.`03_gold`.dim_customer c
  ON f.customer_id = c.customer_id;

-- =============================================================================
-- 8. Constraints informacionais (Primary / Foreign Keys NOT ENFORCED)
-- =============================================================================
ALTER TABLE smart_claims_dev.`03_gold`.dim_date ALTER COLUMN date_key SET NOT NULL;
ALTER TABLE smart_claims_dev.`03_gold`.dim_date ADD CONSTRAINT pk_dim_date PRIMARY KEY (date_key);

ALTER TABLE smart_claims_dev.`03_gold`.dim_customer ALTER COLUMN customer_id SET NOT NULL;
ALTER TABLE smart_claims_dev.`03_gold`.dim_customer ADD CONSTRAINT pk_dim_customer PRIMARY KEY (customer_id);

ALTER TABLE smart_claims_dev.`03_gold`.dim_policy ALTER COLUMN policy_no SET NOT NULL;
ALTER TABLE smart_claims_dev.`03_gold`.dim_policy ADD CONSTRAINT pk_dim_policy PRIMARY KEY (policy_no);
ALTER TABLE smart_claims_dev.`03_gold`.dim_policy ADD CONSTRAINT fk_dim_policy_customer FOREIGN KEY (customer_id) REFERENCES smart_claims_dev.`03_gold`.dim_customer(customer_id);

ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ALTER COLUMN claim_no SET NOT NULL;
ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ADD CONSTRAINT pk_fact_claims PRIMARY KEY (claim_no);
ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ADD CONSTRAINT fk_fact_claims_policy FOREIGN KEY (policy_no) REFERENCES smart_claims_dev.`03_gold`.dim_policy(policy_no);
ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ADD CONSTRAINT fk_fact_claims_customer FOREIGN KEY (customer_id) REFERENCES smart_claims_dev.`03_gold`.dim_customer(customer_id);
ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ADD CONSTRAINT fk_fact_claims_incident_date FOREIGN KEY (incident_date_key) REFERENCES smart_claims_dev.`03_gold`.dim_date(date_key);
ALTER TABLE smart_claims_dev.`03_gold`.fact_claims ADD CONSTRAINT fk_fact_claims_claim_date FOREIGN KEY (claim_date_key) REFERENCES smart_claims_dev.`03_gold`.dim_date(date_key);
