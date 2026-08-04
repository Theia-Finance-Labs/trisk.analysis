# Pre-run TRISK data-coverage report

Reports which obligors (and how much exposure) TRISK will actually see
BEFORE any model run: for every portfolio obligor, whether its
\`company_id\` exists in the asset data and (optionally) the financial
data. An obligor is \`runnable\` when it is present in assets and — if
financial data is supplied — also in financials. \`company_id\` is
coerced with \`as.character()\` on every side before matching, so
integer/character key mismatches across inputs still match. Loud by
default: emits a \`warning()\` naming the excluded \`company_id\`(s)
whenever the runnable exposure share falls below 1.

This is a data function (plain data frames), not a presentation table —
pipe \`\$by_company\` into your own kable/ggplot if you need a display.

## Usage

``` r
trisk_coverage_report(portfolio_data, assets_data, financial_data = NULL)
```

## Arguments

- portfolio_data:

  Data frame of loans; requires \`company_id\` and
  \`exposure_value_usd\`. \`company_name\` and \`term\` are optional
  (\`company_name\` is carried through, NA-filled when absent).

- assets_data:

  Data frame of TRISK production assets; requires \`company_id\`.

- financial_data:

  Optional data frame of TRISK financial features; requires
  \`company_id\` when supplied. NULL (default) skips the financials
  check: \`in_financials\` is NA and runnability is driven by assets
  only.

## Value

A list with two plain tibbles:

- by_company:

  One row per obligor: \`company_id\` (character), \`company_name\` (NA
  when absent from the input), \`n_loans\`, \`exposure_value_usd\`
  (summed across loans), \`in_assets\` (logical), \`in_financials\`
  (logical; NA when \`financial_data\` is NULL), and \`runnable =
  in_assets & (in_financials \| is.na(in_financials))\`.

- summary:

  One row: \`n_loans\`, \`n_obligors\`, \`n_obligors_in_assets\`,
  \`n_obligors_in_financials\` (NA when \`financial_data\` is NULL),
  \`n_obligors_runnable\`, \`exposure_total_usd\`,
  \`exposure_runnable_usd\`, \`exposure_coverage_share\` (runnable /
  total exposure; NA when total exposure is 0).

## Examples

``` r
portfolio <- data.frame(
  company_id         = c("C1", "C1", "C2"),
  exposure_value_usd = c(100, 50, 200)
)
assets <- data.frame(company_id = c("C1", "C2"))
report <- trisk_coverage_report(portfolio, assets)
report$summary$exposure_coverage_share # 1: everything is runnable
#> [1] 1
```
