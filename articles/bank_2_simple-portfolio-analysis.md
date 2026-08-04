# Bank workflow 2: Simple portfolio analysis

``` r

library(trisk.analysis)
library(dplyr)
#> 
#> Attaching package: 'dplyr'
#> The following objects are masked from 'package:stats':
#> 
#>     filter, lag
#> The following objects are masked from 'package:base':
#> 
#>     intersect, setdiff, setequal, union
library(magrittr)
```

## Overview

This vignette walks through running TRISK on a bank loan book with
[`run_trisk_on_simple_portfolio()`](../reference/run_trisk_on_simple_portfolio.md)
— the bank entry point. You bring company exposures, terms, and
loss-given-default (no `country_iso2` column needed), and TRISK runs and
allocates each loan’s exposure across the company’s technologies for
you. The per-technology results feed the equity- (NPV, exposure) and
credit-risk (PD, expected-loss) plots directly.

> **A loan is company-level.** Give one row per loan with a
> company-level exposure (no `sector` or `technology` column). TRISK
> reads each business line from the asset data, computes a separate NPV
> path per technology, and allocates the loan’s exposure across them by
> baseline-NPV share. Probability of default is modelled at the
> company/sector level, so a debtor’s technologies share one PD and
> therefore one percentage change in expected loss, by design - the
> per-technology variation lives in the NPV and exposure split, not in
> PD. A portfolio that arrives already split into separate
> per-technology rows is de-duplicated back to the single company loan
> (and ambiguous inputs, such as a half-filled sector/technology, are
> flagged), so exposure is not double-counted.

## Inputs

> **Input data — where your data goes.** TRISK needs **five inputs**:
> four that describe the world — **assets**, **scenarios**, **NGFS
> carbon price** and **financial features** — plus your **portfolio**.
> The main portfolio file is **`portfolio_ids`** (matched by
> `company_id`); `portfolio_names` and `portfolio_countries` are
> options. **The CSVs loaded below are placeholders** (bundled samples)
> — replace them with your own files. See [Inputs and
> outputs](bank_1_inputs-and-outputs.md) for
> [`setup_trisk_inputs()`](../reference/setup_trisk_inputs.md) and the
> `trisk_inputs/` folder convention.

The simple runner needs the four TRISK model inputs, bundled with
`trisk.analysis` as mock data (fictional obligors on real NGFS 2024
pathways):

``` r

assets_testdata <- read.csv(system.file("testdata", "mock_assets.csv", package = "trisk.analysis", mustWork = TRUE))
scenarios_testdata <- read.csv(system.file("testdata", "mock_scenarios.csv", package = "trisk.analysis", mustWork = TRUE))
financial_features_testdata <- read.csv(system.file("testdata", "mock_financial_features.csv", package = "trisk.analysis", mustWork = TRUE))
ngfs_carbon_price_testdata <- read.csv(system.file("testdata", "mock_ngfs_carbon_price.csv", package = "trisk.analysis", mustWork = TRUE))
```

They also share the same scenario settings — a baseline and a target
scenario, plus the geography to evaluate:

``` r

baseline_scenario <- "NGFS2024GCAM_CP"
target_scenario <- "NGFS2024GCAM_NZ2050"
scenario_geography <- "Global"
```

The portfolio schema is covered in the example below.

## Minimal example

[`run_trisk_on_simple_portfolio()`](../reference/run_trisk_on_simple_portfolio.md)
expects a portfolio with just five columns:

- `company_id`
- `company_name`
- `exposure_value_usd`
- `term`
- `loss_given_default`

No `country_iso2` is required. Load the bundled mock loan book — nine
loans to eight obligors (one obligor, Rhenus Energie, carries two loans
at different terms, as real books do):

``` r

simple_portfolio <- read.csv(
  system.file("testdata", "mock_portfolio.csv", package = "trisk.analysis", mustWork = TRUE)
)
simple_portfolio
#>   company_id                 company_name exposure_value_usd term
#> 1        101   Vistula Power & Lignite SA           12400000    3
#> 2        102            Rhenus Energie AG           24700000    2
#> 3        102            Rhenus Energie AG           15300000    5
#> 4        103       Meridian Petroleum Plc           18200000    4
#> 5        104   Boreal Offshore Energy ASA           21600000    3
#> 6        105 Kanto Minerals & Power Corp.            8900000    2
#> 7        106       Nordlys Renewables ASA           30500000    5
#> 8        107     Ganga Thermal Power Ltd.           13800000    4
#> 9        108   Main-Franken Stadtwerke AG           19700000    3
#>   loss_given_default
#> 1               0.45
#> 2               0.40
#> 3               0.40
#> 4               0.55
#> 5               0.50
#> 6               0.60
#> 7               0.35
#> 8               0.55
#> 9               0.42
```

## Coverage: what share of the book does TRISK see?

Before running the model, confirm the model can see the book. Coverage
is the first slide any validation committee asks for, and unmatched
counterparties are the top real-world failure: a `company_id` with no
row in the asset (or financial) data is silently absent from every
result downstream. Run the check *before* the model —
[`trisk_coverage_report()`](../reference/trisk_coverage_report.md) warns
whenever coverage falls short of 100%:

``` r

coverage <- trisk_coverage_report(simple_portfolio, assets_testdata, financial_features_testdata)
knitr::kable(coverage$summary)
```

| n_loans | n_obligors | n_obligors_in_assets | n_obligors_in_financials | n_obligors_runnable | exposure_total_usd | exposure_runnable_usd | exposure_coverage_share |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 9 | 8 | 8 | 8 | 8 | 165100000 | 165100000 | 1 |

Per obligor — which side of the join fails, and whether the loan is
runnable:

``` r

knitr::kable(coverage$by_company)
```

| company_id | company_name | n_loans | exposure_value_usd | in_assets | in_financials | runnable |
|:---|:---|---:|---:|:---|:---|:---|
| 101 | Vistula Power & Lignite SA | 1 | 12400000 | TRUE | TRUE | TRUE |
| 102 | Rhenus Energie AG | 2 | 40000000 | TRUE | TRUE | TRUE |
| 103 | Meridian Petroleum Plc | 1 | 18200000 | TRUE | TRUE | TRUE |
| 104 | Boreal Offshore Energy ASA | 1 | 21600000 | TRUE | TRUE | TRUE |
| 105 | Kanto Minerals & Power Corp. | 1 | 8900000 | TRUE | TRUE | TRUE |
| 106 | Nordlys Renewables ASA | 1 | 30500000 | TRUE | TRUE | TRUE |
| 107 | Ganga Thermal Power Ltd. | 1 | 13800000 | TRUE | TRUE | TRUE |
| 108 | Main-Franken Stadtwerke AG | 1 | 19700000 | TRUE | TRUE | TRUE |

On the mock book coverage is 100%: all eight obligors match both the
asset and financial data, so every loan reaches the model. A number
below 100% means the excluded exposure is silently unstressed —
portfolio-level results speak only for the covered share, so reconcile
the unmatched names before quoting them.

Run the model:

``` r

simple_results <- run_trisk_on_simple_portfolio(
  assets_data = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data = ngfs_carbon_price_testdata,
  portfolio_data = simple_portfolio,
  baseline_scenario = baseline_scenario,
  target_scenario = target_scenario,
  scenario_geography = scenario_geography
)
#> -- Start Trisk-- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk.

portfolio_results_tech_detail <- simple_results$portfolio_results_tech_detail
portfolio_results <- simple_results$portfolio_results
```

### NPV-based exposure allocation

The simple runner adds a column the full runner does not:
`exposure_value_usd_share`. A single loan exposure has to be spread
across the company’s technologies before technology-level risk can be
attributed to it. TRISK allocates exposure from baseline NPV shares at
company/sector/technology level:

1.  compute baseline NPV share per run;
2.  allocate exposure with that share;
3.  average after dropping `run_id`;
4.  re-scale so exposure totals match the original portfolio exposure.

``` r

portfolio_results_tech_detail |>
  dplyr::select(
    company_id, term, sector, technology,
    exposure_value_usd_share,
    net_present_value_baseline
  ) |>
  utils::head(10)
#>    company_id term sector    technology exposure_value_usd_share
#> 1         101    3   Coal          Coal                8268799.0
#> 2         101    3  Power       CoalCap                2385027.3
#> 3         101    3  Power        GasCap                      0.0
#> 4         101    3  Power RenewablesCap                1746173.7
#> 5         102    2  Power       CoalCap                5112701.3
#> 6         102    2  Power        GasCap               18353997.0
#> 7         102    2  Power      HydroCap                 663298.9
#> 8         102    2  Power        OilCap                 163553.8
#> 9         102    2  Power RenewablesCap                 406449.0
#> 10        102    5  Power       CoalCap                3166976.9
#>    net_present_value_baseline
#> 1                    97528861
#> 2                    28130929
#> 3                           0
#> 4                    20595776
#> 5                   311771227
#> 6                  1119222079
#> 7                    40447798
#> 8                     9973470
#> 9                    24785157
#> 10                  311771227
```

Because `exposure_value_usd_share` is computed after dropping `run_id`,
it is constant across runs for a given
`(company_id, term, sector, technology)`.

``` r

exposure_share_check <- portfolio_results_tech_detail |>
  dplyr::distinct(
    company_id, term, sector, technology,
    exposure_value_usd_share
  ) |>
  dplyr::group_by(company_id, term) |>
  dplyr::summarise(allocated_exposure = sum(exposure_value_usd_share, na.rm = TRUE), .groups = "drop") |>
  dplyr::left_join(
    portfolio_results |>
      dplyr::group_by(company_id, term) |>
      dplyr::summarise(original_exposure = sum(exposure_value_usd, na.rm = TRUE), .groups = "drop"),
    by = c("company_id", "term")
  ) |>
  dplyr::mutate(gap = allocated_exposure - original_exposure)

exposure_share_check
#> # A tibble: 9 × 5
#>   company_id  term allocated_exposure original_exposure           gap
#>   <chr>      <int>              <dbl>             <int>         <dbl>
#> 1 101            3           12400000          12400000 0            
#> 2 102            2           24700000          24700000 0            
#> 3 102            5           15300000          15300000 0            
#> 4 103            4           18200000          18200000 0            
#> 5 104            3           21600000          21600000 0            
#> 6 105            2            8900000           8900000 0            
#> 7 106            5           30500000          30500000 0.00000000373
#> 8 107            4           13800000          13800000 0            
#> 9 108            3           19700000          19700000 0
```

The `gap` column should be close to zero (floating-point tolerance) —
confirming allocated exposure reconciles back to the original loan
amounts.

## Plotting the per-technology results

The simple runner’s `portfolio_results_tech_detail` carries
per-technology NPV, PD, and expected-loss columns — exactly what the
package plotting helpers need. Expose the NPV-share-allocated exposure
(`exposure_at_default`) as `exposure_value_usd` so the plots can
aggregate it, then pass the frame in:

``` r

npv_analysis <- portfolio_results_tech_detail |>
  dplyr::mutate(exposure_value_usd = exposure_at_default)
```

**Equity risk** — average percentage NPV change per technology:

``` r

pipeline_trisk_npv_change_plot(npv_analysis)
#> Joining with `by = join_by(sector, technology)`
```

![](bank_2_simple-portfolio-analysis_files/figure-html/unnamed-chunk-11-1.png)

**Resulting portfolio exposure change** — the grey bar is each sector’s
current exposure, and the coloured slice carved out of it is the NPV
shock applied to that exposure (red = value destroyed, green above =
value gained). It shows how much *market value* the shock moves, not
expected credit loss:

``` r

pipeline_trisk_exposure_change_plot(npv_analysis)
#> Joining with `by = join_by(sector, technology)`
```

![](bank_2_simple-portfolio-analysis_files/figure-html/unnamed-chunk-12-1.png)

**Bonds & loans risk** — average PDs at baseline and shock:

``` r

pipeline_trisk_pd_term_plot(npv_analysis)
#> Joining with `by = join_by(sector, term)`
```

![](bank_2_simple-portfolio-analysis_files/figure-html/unnamed-chunk-13-1.png)

**Resulting portfolio expected loss** — baseline versus shock expected
loss (EL = EAD × LGD × PD) as two side-by-side bars per sector. Unlike
the exposure-change plot above, this reports absolute *loss levels*
under each scenario, so the shock’s effect is the gap between the two
bars rather than a slice carved out of an exposure reference:

``` r

pipeline_trisk_expected_loss_plot(npv_analysis)
#> Joining with `by = join_by(sector)`
```

![](bank_2_simple-portfolio-analysis_files/figure-html/unnamed-chunk-14-1.png)

## Technology mix: NPV value vs exposure

[`pipeline_trisk_tech_mix()`](../reference/pipeline_trisk_tech_mix.md)
shows each sector’s technology composition two ways — as a share of
baseline NPV value and as a share of exposure (EAD) — with technologies
rendered as shades of the sector’s colour (darkest = most
carbon-intensive). The two bases can disagree: a technology can be a
large share of *value* yet a small share of *exposure* (or the reverse),
so reporting only one basis can mislead the credit read. The mock book’s
obligors carry two to five technologies each (coal, gas, hydro, oil and
renewables capacity), so the mix and its value-vs-exposure gaps are
visible directly.

``` r

pipeline_trisk_tech_mix(npv_analysis)
```

![](bank_2_simple-portfolio-analysis_files/figure-html/unnamed-chunk-15-1.png)

## Interpretation

- The **simple runner** is the fastest way to attribute climate
  transition risk to a known book. Its `exposure_value_usd_share` lets
  you see how each loan’s exposure spreads across a company’s
  technologies, so you can spot which technology mix drives a
  counterparty’s risk.
- A negative NPV change and a rising shock PD on the same technology
  flag where the transition both erodes asset value and lifts default
  probability — the positions to scrutinise first.

## Caveats

- Exposure allocation in the simple runner is NPV-share based and
  reconciles to the original totals only up to floating-point tolerance
  — confirm the `gap` before relying on allocated figures.
- The scenarios, geography, and bundled test data here are illustrative.
  Swap in your own asset, scenario, financial, and carbon-price inputs
  for production analysis.

## See also

- `getting-started` — install and run a first TRISK analysis.
- `inputs-and-outputs` — the input schemas and output tables in detail.
- `pd-el-integration` — turning TRISK output into PD and expected-loss
  measures.
- `sensitivity-analysis` — varying scenarios and parameters across runs.
