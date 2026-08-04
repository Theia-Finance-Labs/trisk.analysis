# Counterparty EL Adjustment Ranking Table

Ranks obligors by the size of their climate EL adjustment and renders
the top movers as a kableExtra HTML table, styled like
\[pipeline_trisk_el_sector_breakdown_table()\]. Positions are first
collapsed to one row per obligor (\`company_id\`): position count,
sector label (the single sector, or "Multiple" when the obligor spans
several), summed notional exposure (\`exposure_at_default\` preferred,
\`exposure_value_usd\` fallback — same preference as the integration
aggregates), and summed internal/adjusted/adjustment EL. The signed
adjustment is also expressed in bps of the obligor's notional exposure
(NA when exposure is zero).

The full ranked obligor-level data frame (ALL obligors, not just the
displayed \`top_n\`) is attached as \`attr(result, "data")\` for export.

## Usage

``` r
pipeline_trisk_counterparty_rank_table(
  el_portfolio,
  top_n = 10,
  rank_by = c("abs_adjustment", "adjustment_bps")
)
```

## Arguments

- el_portfolio:

  The \`\$portfolio\` element from \[integrate_el()\] — one row per
  company/term/technology with \`company_id\`, \`sector\`,
  \`internal_el\`, \`trisk_adjusted_el\`, \`el_adjustment\`, and a
  notional exposure column (\`exposure_at_default\` or
  \`exposure_value_usd\`). A \`company_name\` column is optional and
  shown in the Company column when present.

- top_n:

  Number of obligors to display. Default 10. Must be \>= 1; when larger
  than the number of obligors, all obligors are shown.

- rank_by:

  Ranking metric: "abs_adjustment" (default) orders by
  \`abs(el_adjustment)\` descending — the biggest movers in USD terms,
  both directions; "adjustment_bps" orders by \`abs(adjustment_bps)\`
  descending — the biggest movers relative to the obligor's own
  exposure.

## Value

A \`knitr_kable\` object with the full ranked obligor-level data frame
in \`attr(., "data")\`.
