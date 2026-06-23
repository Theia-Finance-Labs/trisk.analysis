# Allocate exposure across a technology-resolved portfolio by NPV share

Row-level counterpart of
[`add_exposure_share_from_npv`](add_exposure_share_from_npv.md) for
portfolios that already carry `sector`/`technology`. Exposure is
anchored at the debtor / country / term / LGD level first (so a company
exposure that is repeated across its technology rows is de-duplicated,
not double-counted) and then split across technologies by baseline-NPV
share. Same non-negative guard as the company-level allocator: negative
technology NPVs are clamped to 0 and an all-non-positive company is
split equally across its technologies (with a warning). The per-debtor
exposure still reconciles to the original loan total.

## Usage

``` r
add_exposure_share_from_npv_row_level(portfolio_results)
```

## Arguments

- portfolio_results:

  Joined portfolio/TRISK data carrying `sector`/`technology` and
  `net_present_value_baseline`.

## Value

Input dataframe with an additional `exposure_value_usd_share` column.
