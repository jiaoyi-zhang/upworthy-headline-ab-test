-- ============================================================
-- A/B test analysis: Upworthy Research Archive (exploratory set)
-- Table: ab_test.upworthy  (the CSV uploaded to BigQuery)
-- Source: Matias et al. (2021), Scientific Data. CC BY 4.0.
--
-- Each row = one "package" (headline + image) in a test.
-- Rows with the same clickability_test_id were tested against each other.
-- CTR (click-through rate) = clicks / impressions.
--
-- This file has no "problem" column, so the period the archive team
-- flagged for broken randomization is removed by date:
--   2013-06-25 to 2014-01-10
--
-- Run each query separately, in order (Query 1 creates a table
-- that Query 2 uses).
-- ============================================================


-- ------------------------------------------------------------
-- Query 0: Data check
-- ------------------------------------------------------------
SELECT
  COUNT(*)                              AS total_rows,
  COUNT(DISTINCT clickability_test_id)  AS total_tests,
  MIN(created_at)                       AS first_test,
  MAX(created_at)                       AS last_test,
  COUNTIF(DATE(created_at) BETWEEN DATE '2013-06-25' AND DATE '2014-01-10')
                                        AS rows_in_flagged_period,
  COUNTIF(impressions IS NULL OR impressions = 0) AS rows_without_impressions
FROM ab_test.upworthy;


-- ------------------------------------------------------------
-- Query 1: Two-proportion z-test on every clean 2-variant test
-- Saves the results as a new table: ab_test.two_variant_tests
-- |z_score| > 1.96  ->  difference is significant at the 95% level
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE ab_test.two_variant_tests AS
WITH clean AS (
  SELECT *
  FROM ab_test.upworthy
  WHERE DATE(created_at) NOT BETWEEN DATE '2013-06-25' AND DATE '2014-01-10'
    AND impressions > 0
),
two_variant AS (
  SELECT clickability_test_id
  FROM clean
  GROUP BY clickability_test_id
  HAVING COUNT(*) = 2
),
pairs AS (
  SELECT
    c.clickability_test_id,
    ARRAY_AGG(STRUCT(c.headline, c.impressions, c.clicks)
              ORDER BY SAFE_DIVIDE(c.clicks, c.impressions) DESC) AS v
  FROM clean c
  JOIN two_variant USING (clickability_test_id)
  GROUP BY c.clickability_test_id
),
stats AS (
  SELECT
    clickability_test_id,
    v[OFFSET(0)].headline    AS higher_ctr_headline,
    v[OFFSET(1)].headline    AS lower_ctr_headline,
    v[OFFSET(0)].impressions AS n1,
    v[OFFSET(0)].clicks      AS x1,
    v[OFFSET(1)].impressions AS n2,
    v[OFFSET(1)].clicks      AS x2
  FROM pairs
),
rates AS (
  SELECT *, x1 / n1 AS p1, x2 / n2 AS p2, (x1 + x2) / (n1 + n2) AS p_pool
  FROM stats
)
SELECT
  clickability_test_id,
  higher_ctr_headline,
  lower_ctr_headline,
  n1 + n2                                    AS total_impressions,
  ROUND(100 * p1, 3)                         AS higher_ctr_pct,
  ROUND(100 * p2, 3)                         AS lower_ctr_pct,
  ROUND(100 * (p1 - p2) / p2, 1)             AS relative_lift_pct,
  ROUND((p1 - p2) / SQRT(p_pool * (1 - p_pool) * (1 / n1 + 1 / n2)), 2) AS z_score
FROM rates
WHERE p2 > 0 AND p_pool > 0 AND p_pool < 1;


-- ------------------------------------------------------------
-- Query 2: How often does a headline change actually matter?
-- ------------------------------------------------------------
SELECT
  COUNT(*)                                           AS tests,
  COUNTIF(z_score > 1.96)                            AS significant_tests,
  ROUND(100 * COUNTIF(z_score > 1.96) / COUNT(*), 1) AS pct_significant,
  APPROX_QUANTILES(relative_lift_pct, 2)[OFFSET(1)]  AS median_lift_all_pct,
  APPROX_QUANTILES(IF(z_score > 1.96, relative_lift_pct, NULL), 2)[OFFSET(1)]
                                                     AS median_lift_significant_pct,
  APPROX_QUANTILES(total_impressions, 2)[OFFSET(1)]  AS median_impressions_per_test
FROM ab_test.two_variant_tests;


-- ------------------------------------------------------------
-- Query 3: Which headline features win?
-- Compares each headline with the other headlines in the SAME test,
-- so topic and timing are held constant.
-- avg_relative_ctr = 1.00 -> same as the test average
--                    1.05 -> 5% higher CTR than the test average
-- ------------------------------------------------------------
WITH clean AS (
  SELECT *
  FROM ab_test.upworthy
  WHERE DATE(created_at) NOT BETWEEN DATE '2013-06-25' AND DATE '2014-01-10'
    AND impressions > 0
    AND headline IS NOT NULL
),
features AS (
  SELECT
    clickability_test_id,
    clicks / impressions                                  AS ctr,
    REGEXP_CONTAINS(headline, r'\d')                      AS has_number,
    STRPOS(headline, '?') > 0                             AS is_question,
    REGEXP_CONTAINS(LOWER(headline), r'\byou\b|\byour\b') AS says_you,
    LENGTH(headline) > 80                                 AS is_long
  FROM clean
),
relative AS (
  SELECT
    *,
    SAFE_DIVIDE(ctr, AVG(ctr) OVER (PARTITION BY clickability_test_id)) AS rel_ctr
  FROM features
)
SELECT 'Contains a number' AS feature, has_number AS present,
       COUNT(*) AS headlines, ROUND(AVG(rel_ctr), 3) AS avg_relative_ctr
FROM relative WHERE rel_ctr IS NOT NULL GROUP BY 1, 2
UNION ALL
SELECT 'Is a question', is_question, COUNT(*), ROUND(AVG(rel_ctr), 3)
FROM relative WHERE rel_ctr IS NOT NULL GROUP BY 1, 2
UNION ALL
SELECT 'Says "you/your"', says_you, COUNT(*), ROUND(AVG(rel_ctr), 3)
FROM relative WHERE rel_ctr IS NOT NULL GROUP BY 1, 2
UNION ALL
SELECT 'Longer than 80 characters', is_long, COUNT(*), ROUND(AVG(rel_ctr), 3)
FROM relative WHERE rel_ctr IS NOT NULL GROUP BY 1, 2
ORDER BY feature, present;
