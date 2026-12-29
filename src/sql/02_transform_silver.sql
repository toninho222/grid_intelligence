-- Transformacao Silver (smart_claims_dev)
-- Origem: smart_claims_dev.`01_bronze`.{claims, customers, policies}
-- Destino: smart_claims_dev.`02_silver`.`.{claims, customers, policies}
-- Regras: tipos corretos, texto padronizado, nulo de verdade,
--         valor impossivel vira NULL, deduplicacao pela chave.

CREATE OR REPLACE TABLE smart_claims_dev.`02_silver`.customers AS
SELECT * EXCEPT (rn) FROM (
  SELECT
    CAST(customer_id AS BIGINT) AS customer_id,
    TRY_TO_DATE(NULLIF(TRIM(date_of_birth), 'null'), 'dd-MM-yyyy') AS date_of_birth,
    INITCAP(TRIM(borough)) AS borough,
    INITCAP(TRIM(neighborhood)) AS neighborhood,
    TRIM(zip_code) AS zip_code,
    TRIM(SPLIT(name, ',')[1]) AS first_name,
    TRIM(SPLIT(name, ',')[0]) AS last_name,
    _ingested_at,
    current_timestamp() AS _silver_processed_at,
    ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY _ingested_at DESC) AS rn
  FROM smart_claims_dev.`01_bronze`.customers
  WHERE customer_id IS NOT NULL
) WHERE rn = 1;

CREATE OR REPLACE TABLE smart_claims_dev.`02_silver`.policies AS
SELECT * EXCEPT (rn) FROM (
  SELECT
    TRIM(POLICY_NO) AS policy_no,
    CAST(CUST_ID AS BIGINT) AS customer_id,
    UPPER(TRIM(POLICYTYPE)) AS policy_type,
    POL_ISSUE_DATE AS policy_issue_date,
    POL_EFF_DATE AS policy_effective_date,
    POL_EXPIRY_DATE AS policy_expiry_date,
    INITCAP(TRIM(MAKE)) AS make, 
    INITCAP(TRIM(MODEL)) AS model,
    CAST(TRY_CAST(MODEL_YEAR AS DOUBLE) AS INT) AS model_year,
    UPPER(TRIM(CHASSIS_NO)) AS chassis_no,
    INITCAP(TRIM(USE_OF_VEHICLE)) AS use_of_vehicle,
    INITCAP(TRIM(PRODUCT)) AS product,

    CAST(SUM_INSURED AS DECIMAL(18,2)) AS sum_insured,
    CAST(PREMIUM AS DECIMAL(18,2)) AS premium,
    CAST(DEDUCTABLE AS DECIMAL(18,2)) AS deductible,
    _ingested_at,
    current_timestamp() AS _silver_processed_at,
    ROW_NUMBER() OVER (PARTITION BY POLICY_NO ORDER BY _ingested_at DESC) AS rn
  FROM smart_claims_dev.`01_bronze`.policies
  WHERE POLICY_NO IS NOT NULL
) WHERE rn = 1;

CREATE OR REPLACE TABLE smart_claims_dev.`02_silver`.claims AS
SELECT * EXCEPT (rn) FROM (
  SELECT
    TRIM(claim_no) AS claim_no,
    TRIM(policy_no) AS policy_no,
    claim_date,
    date AS incident_date,
    CASE WHEN hour BETWEEN 0 AND 23 THEN hour END AS incident_hour,
    INITCAP(TRIM(type)) AS claim_type,
    INITCAP(TRIM(severity)) AS severity,
    INITCAP(TRIM(collision_type)) AS collision_type,
    number_of_vehicles_involved,
    number_of_witnesses,
    suspicious_activity,
    months_as_customer,
    CASE WHEN age BETWEEN 16 AND 110 THEN CAST(age AS INT) END AS age,
    INITCAP(TRIM(insured_relationship)) AS insured_relationship,
    CASE WHEN license_issue_date BETWEEN DATE'1950-01-01' AND current_date()
         THEN license_issue_date END AS license_issue_date,
    CAST(injury AS DECIMAL(18,2)) AS injury_amount,
    CAST(property AS DECIMAL(18,2)) AS property_amount,
    CAST(vehicle AS DECIMAL(18,2)) AS vehicle_amount,
    CAST(total AS DECIMAL(18,2)) AS total_amount,
    _ingested_at,
    current_timestamp() AS _silver_processed_at,
    ROW_NUMBER() OVER (PARTITION BY claim_no ORDER BY _ingested_at DESC) AS rn
  FROM smart_claims_dev.`01_bronze`.claims
  WHERE claim_no IS NOT NULL
) WHERE rn = 1;