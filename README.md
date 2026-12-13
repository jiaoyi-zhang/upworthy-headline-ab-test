# Headline A/B Test Analysis: Upworthy Research Archive

Using thousands of real headline experiments from the news site Upworthy to answer two questions: how often does changing a headline make a real difference, and what kinds of headlines tend to win?

**Tools:** Google BigQuery (SQL), two-proportion z-test

## Data

- **Source:** [The Upworthy Research Archive](https://osf.io/jd64p/) (exploratory dataset), Matias et al. (2021), *Scientific Data*. License: CC BY 4.0.
- **Size:** 22,666 headline/image versions from 4,873 tests, January 2013 to April 2015
- **Structure:** each row is one version (a headline + image package). Rows with the same `clickability_test_id` were shown to readers at random and compared against each other.
- **Metric:** click-through rate (CTR) = `clicks` / `impressions`

The raw data is not stored in this repo. Download the CSV from the link above and upload it to BigQuery as `ab_test.upworthy`.

## Data cleaning

- The archive team flagged tests from **June 25, 2013 to January 10, 2014** as having possible randomization problems. This version of the file has no flag column, so I removed that period by date (4,278 rows). Checking that an experiment was run correctly comes before reading its results.
- Removed versions with zero impressions (none were found).

## Analysis 1: How often does a headline change matter?

For every clean test with exactly two versions, I ran a **two-proportion z-test** on CTR. A result with |z| > 1.96 is significant at the 95% level.

| Metric | Result |
|---|---:|
| Clean two-version tests | 99 |
| Significant at 95% | 17 (17.2%) |
| Median relative lift, all tests | 17.1% |
| Median relative lift, significant tests | 59.0% |
| Median impressions per test | 7,232 |

- Most headline changes (about 83%) did **not** produce a difference we can be confident in.
- When a difference was significant, the winning headline's CTR was much higher (median lift 59%). Large lifts were easier to detect because most tests had only a few thousand impressions.

## Analysis 2: Which headline features win?

Each headline was compared only with the other headlines **in the same test**, so the topic and timing are held constant. `avg_relative_ctr` = 1.00 means the same CTR as the test average.

| Feature | Without | With | Difference |
|---|---:|---:|---:|
| Contains a number | 0.997 | 1.012 | about 1.5% higher |
| Is a question | 1.006 | 0.970 | about 3.6% lower |
| Longer than 80 characters | 0.993 | 1.005 | about 1.2% higher |
| Says "you" / "your" | 1.000 | 1.000 | no difference |

Based on 18,384 headlines.

- Question headlines got about **3.6% lower** CTR than other headlines in the same test.
- Headlines with a **number** got about **1.5% higher** CTR.
- Using "you" or "your" made no difference.

## Limitations

- Only 99 tests had exactly two clean versions, so Analysis 1 is a small sample of the archive.
- Analysis 2 compares averages. It shows patterns, not a significance test for each feature.
- The data is from 2013 to 2015 news headlines; what works for readers may differ today and in other settings, such as product pages.

## How to run

1. Download the exploratory CSV from [OSF](https://osf.io/jd64p/).
2. In BigQuery, create a dataset named `ab_test` and upload the CSV as a table named `upworthy` (in Advanced options, check **Allow quoted newlines**).
3. Open [`upworthy_ab_test.sql`](upworthy_ab_test.sql) and run Query 0 to 3 in order.

## Reference

Matias, J. N., Munger, K., Le Quere, M. A., & Ebersole, C. (2021). The Upworthy Research Archive, a time series of 32,487 experiments in U.S. media. *Scientific Data*, 8, 195.
