# Aggregate technology-resolved portfolio details back to input-row shape

Row-level counterpart of
[`aggregate_simple_portfolio_results`](aggregate_simple_portfolio_results.md).
Collapses each input portfolio row (`.portfolio_index`) back to one row,
retaining its `sector`/`technology` identity (unlike the company-level
aggregator, which drops them).

## Usage

``` r
aggregate_simple_portfolio_results_row_level(portfolio_results_detailed)
```

## Arguments

- portfolio_results_detailed:

  Detailed technology-resolved output before dropping
  `exposure_value_usd`.

## Value

Portfolio output with one row per input portfolio row, keeping
sector/technology.
