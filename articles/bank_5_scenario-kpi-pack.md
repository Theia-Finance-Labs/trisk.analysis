# Bank workflow 5: Scenario KPI pack

``` r

library(trisk.analysis)
library(magrittr)
```

## Overview

One scenario is an opinion; a panel is a risk picture. Supervisory
exercises and ICAAP templates ask for the *same portfolio* under several
transition scenarios side by side — not a single number. This vignette
runs the loan book through a suite of target scenarios against one
Current Policies baseline, pushes each run through the full PD/EL
integration of [`pd-el-integration`](bank_4_pd-el-integration.md), and
stacks the one-row KPI summaries (P3a/P3b) into a scenario panel: one
row per scenario, directly comparable, ready for a committee pack.

Everything here is assembled from functions the earlier vignettes
already use — the pack is a loop, not new machinery.

## Inputs

> **Input data — where your data goes.** TRISK needs **five inputs**:
> four that describe the world — **assets**, **scenarios**, **NGFS
> carbon price** and **financial features** — plus your **portfolio**.
> This workflow uses the `internal_pd` portfolio variant, because each
> scenario run ends in the PD/EL integration. **The CSVs loaded below
> are placeholders** (bundled samples) — replace them with your own
> files. See [Inputs and outputs](bank_1_inputs-and-outputs.md) for
> [`setup_trisk_inputs()`](../reference/setup_trisk_inputs.md) and the
> `trisk_inputs/` folder convention.

``` r

assets_testdata    <- read.csv(system.file("testdata", "mock_assets.csv",    package = "trisk.analysis"))
scenarios_testdata <- read.csv(system.file("testdata", "mock_scenarios.csv", package = "trisk.analysis"))
fin_testdata       <- read.csv(system.file("testdata", "mock_financial_features.csv", package = "trisk.analysis"))
carbon_testdata    <- read.csv(system.file("testdata", "mock_ngfs_carbon_price.csv", package = "trisk.analysis"))
portfolio_ids_internal_pd <- read.csv(system.file("testdata", "mock_portfolio_internal_pd.csv",
                                                  package = "trisk.analysis"))

portfolio_simple <- portfolio_ids_internal_pd[, c(
  "company_id", "company_name", "exposure_value_usd", "term", "loss_given_default"
)]

# Obligor-level internal PD and EL lookups — same construction as
# `pd-el-integration` (one row per company_id; EL is additive over an
# obligor's loans, so it is summed).
internal_pd_lookup <- unique(portfolio_ids_internal_pd[, c("company_id", "internal_pd")])
internal_pd_lookup$company_id <- as.character(internal_pd_lookup$company_id)

internal_el_lookup <- portfolio_ids_internal_pd
internal_el_lookup$company_id <- as.character(internal_el_lookup$company_id)
internal_el_lookup$internal_el_loan <-
  internal_el_lookup$exposure_value_usd *
  internal_el_lookup$loss_given_default *
  internal_el_lookup$internal_pd
internal_el_lookup <- stats::aggregate(
  internal_el ~ company_id,
  data = data.frame(company_id = internal_el_lookup$company_id,
                    internal_el = internal_el_lookup$internal_el_loan),
  FUN = sum
)
```

## The scenario suite

The suite holds everything fixed — book, baseline, geography, shock
year, financial assumptions — and varies only the target scenario’s
ambition. The bundled mock scenarios carry the NGFS 2024 GCAM family, so
the suite below is Net Zero 2050, Below 2°C, and Delayed Transition,
each against Current Policies. The same loop takes any list of valid
pairs: vary the IAM, the shock year, or mix providers —
[`sensitivity-analysis`](bank_3_sensitivity-analysis.md) shows how those
dimensions move raw PDs; this vignette turns any of them into the
bank-impact panel.

``` r

baseline_scenario <- "NGFS2024GCAM_CP"

scenario_suite <- c(
  "Net Zero 2050"      = "NGFS2024GCAM_NZ2050",
  "Below 2C (B2DS)"    = "NGFS2024GCAM_B2DS",
  "Delayed Transition" = "NGFS2024GCAM_DT"
)
```

## Run the pack

One helper runs a single scenario end to end — TRISK on the simple
portfolio, then [`integrate_pd()`](../reference/integrate_pd.md) and
[`integrate_el()`](../reference/integrate_el.md) — and keeps the two
one-row aggregates plus the EL detail:

``` r

run_scenario_kpis <- function(label, target_scenario) {
  res <- run_trisk_on_simple_portfolio(
    assets_data        = assets_testdata,
    scenarios_data     = scenarios_testdata,
    financial_data     = fin_testdata,
    carbon_data        = carbon_testdata,
    portfolio_data     = portfolio_simple,
    baseline_scenario  = baseline_scenario,
    target_scenario    = target_scenario,
    scenario_geography = "Global",
    shock_year         = 2030
  )
  analysis_data <- res$portfolio_results_tech_detail |>
    dplyr::mutate(exposure_value_usd = .data$exposure_at_default)

  result_pd <- integrate_pd(analysis_data, internal_pd = internal_pd_lookup)
  result_el <- integrate_el(analysis_data, internal_el = internal_el_lookup)

  list(
    label        = label,
    target       = target_scenario,
    pd_aggregate = result_pd$aggregate,
    el_aggregate = result_el$aggregate,
    el_portfolio = result_el$portfolio
  )
}

pack <- Map(run_scenario_kpis, names(scenario_suite), scenario_suite)
```

## The KPI panel

The panel is the P3a / P3b headline of `pd-el-integration`, one row per
scenario. The *Internal* columns are identical across rows by
construction — same book, same internal models — which is the panel’s
built-in sanity anchor: only the TRISK-adjusted columns may move.

**PD panel (P3a per scenario):**

``` r

pd_panel <- do.call(rbind, lapply(pack, function(p) {
  data.frame(
    Scenario             = p$label,
    `Internal PD`        = scales::percent(p$pd_aggregate$weighted_pd_internal, accuracy = 0.001),
    `Adjusted PD`        = scales::percent(p$pd_aggregate$weighted_pd_adjusted, accuracy = 0.001),
    `Adjustment (pp)`    = round(p$pd_aggregate$weighted_pd_adjustment * 100, 2),
    check.names = FALSE
  )
}))
rownames(pd_panel) <- NULL
knitr::kable(pd_panel, align = "lrrr")
```

| Scenario           | Internal PD | Adjusted PD | Adjustment (pp) |
|:-------------------|------------:|------------:|----------------:|
| Net Zero 2050      |      1.999% |      3.774% |            1.77 |
| Below 2C (B2DS)    |      1.999% |      3.426% |            1.43 |
| Delayed Transition |      1.999% |      3.170% |            1.17 |

**EL panel (P3b per scenario):**

``` r

el_panel <- do.call(rbind, lapply(pack, function(p) {
  data.frame(
    Scenario              = p$label,
    `Internal EL (USDm)`  = round(p$el_aggregate$total_el_internal / 1e6, 2),
    `Adjusted EL (USDm)`  = round(p$el_aggregate$total_el_adjusted / 1e6, 2),
    `EL Adjustment (USDk)`= round(p$el_aggregate$total_el_adjustment / 1e3, 1),
    `Adjusted EL (bps)`   = round(p$el_aggregate$el_adjusted_bps, 1),
    `Overlay (bps)`       = round(p$el_aggregate$el_adjustment_bps, 1),
    check.names = FALSE
  )
}))
rownames(el_panel) <- NULL
knitr::kable(el_panel, align = "lrrrrr")
```

| Scenario | Internal EL (USDm) | Adjusted EL (USDm) | EL Adjustment (USDk) | Adjusted EL (bps) | Overlay (bps) |
|:---|---:|---:|---:|---:|---:|
| Net Zero 2050 | 8.68 | 8.77 | 88.8 | 531 | 5.4 |
| Below 2C (B2DS) | 8.68 | 8.29 | -391.3 | 502 | -23.7 |
| Delayed Transition | 8.68 | 7.89 | -787.2 | 478 | -47.7 |

The climate overlay in basis points, per scenario:

``` r

overlay <- data.frame(
  scenario = factor(names(scenario_suite), levels = names(scenario_suite)),
  overlay_bps = sapply(pack, function(p) p$el_aggregate$el_adjustment_bps)
)

ggplot2::ggplot(overlay,
                ggplot2::aes(x = .data$scenario, y = .data$overlay_bps,
                             fill = .data$scenario)) +
  ggplot2::geom_col(width = 0.6) +
  ggplot2::scale_fill_manual(values = stats::setNames(
    c("#1b324f", "#00c082", "#ff9623"), names(scenario_suite)
  )) +
  TRISK_PLOT_THEME_FUNC() +
  ggplot2::labs(x = "Target scenario", y = "Climate EL overlay (bps of exposure)",
                fill = "Scenario",
                title = "Climate overlay by scenario",
                subtitle = "EL adjustment / notional exposure; same book, same baseline")
```

![](bank_5_scenario-kpi-pack_files/figure-html/unnamed-chunk-7-1.png)

## Sector view

Where the overlay lands differs by scenario. The sector split of the
signed EL adjustment shows which parts of the book drive each scenario’s
number — a sector can worsen under one pathway and improve under
another:

``` r

sector_panel <- do.call(rbind, lapply(pack, function(p) {
  agg <- p$el_portfolio %>%
    dplyr::group_by(.data$sector) %>%
    dplyr::summarise(el_adjustment = sum(.data$el_adjustment, na.rm = TRUE),
                     .groups = "drop")
  agg$Scenario <- p$label
  agg
}))

sector_wide <- tidyr::pivot_wider(
  sector_panel,
  names_from = "Scenario", values_from = "el_adjustment"
)
sector_wide[, -1] <- round(sector_wide[, -1] / 1e3, 1)
knitr::kable(sector_wide, align = "lrrr",
             caption = "Signed EL adjustment by sector (USD thousands)")
```

| sector  | Net Zero 2050 | Below 2C (B2DS) | Delayed Transition |
|:--------|--------------:|----------------:|-------------------:|
| Coal    |         258.5 |           232.1 |              172.2 |
| Oil&Gas |         773.9 |           515.9 |              511.4 |
| Power   |        -943.5 |         -1139.3 |            -1470.9 |

Signed EL adjustment by sector (USD thousands) {.table}

## Names to escalate

The panel says which scenario binds; the watchlist says which obligors
carry it. Take the scenario with the largest absolute overlay and rank
its movers — the same P5 artefact as in `pd-el-integration`. Note that
“largest absolute overlay” is about magnitude, not direction: on this
book the binding scenario’s overlay is *negative* (the renewables-heavy
Power exposure improves), so the watchlist below leads with the biggest
improvement — read the Direction column, not just the rank:

``` r

binding <- pack[[which.max(sapply(pack, function(p)
  abs(p$el_aggregate$el_adjustment_bps)))]]
binding$label
#> [1] "Delayed Transition"
```

``` r

pipeline_trisk_counterparty_rank_table(binding$el_portfolio, top_n = 5)
```

| Rank | Company | Sector | Positions | Exposure | Internal EL | Adjusted EL | EL Adjustment | Adjustment (bps) | Direction |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 102 — Rhenus Energie AG | Power | 10 | 40.00M | 4.80M | 3.37M | -1.43M | -358.5 bps | ↓ |
| 2 | 103 — Meridian Petroleum Plc | Multiple | 4 | 18.20M | 1.00M | 1.49M | 487.6K | 267.9 bps | ↑ |
| 3 | 104 — Boreal Offshore Energy ASA | Multiple | 3 | 21.60M | 388.8K | 546.4K | 157.6K | 73.0 bps | ↑ |
| 4 | 105 — Kanto Minerals & Power Corp.  | Multiple | 3 | 8.90M | 560.7K | 466.8K | -93.9K | -105.5 bps | ↓ |
| 5 | 108 — Main-Franken Stadtwerke AG | Power | 3 | 19.70M | 248.2K | 294.4K | 46.2K | 23.4 bps | ↑ |

## Interpretation

- **Read the panel level first, then the spread.** The adjusted EL bps
  column is each scenario’s total expected-loss rate; the overlay bps
  column isolates the climate delta. A wide spread across scenarios
  means the book’s risk is scenario-driven — the choice of pathway
  matters more than the model details.
- **The binding scenario is a management number, not a forecast.**
  Committees typically anchor limits or buffers on the most adverse
  plausible pathway rather than a probability-weighted average, because
  scenario probabilities are not defensible quantities.
- **Sector rotation shows up here first.** When one sector’s adjustment
  flips sign between scenarios (renewables-heavy exposure improving
  under net zero, worsening under delay), the panel catches what any
  single-scenario view hides.

## Caveats

- **The panel is not a distribution.** Rows are alternative worlds, not
  draws from one; do not average them or net one row against another. If
  your framework needs a probability-weighted EL, the weights are a
  governance decision outside this package.
- **One dimension varies here.** The suite fixes the IAM (GCAM),
  geography, and shock year. Ambition is usually the first panel a
  committee asks for; for IAM and shock-year uncertainty, sweep them the
  same way (see
  [`sensitivity-analysis`](bank_3_sensitivity-analysis.md)).
- **Integration caveats are inherited.** Every row uses the default
  `zscore` recombination — the floor/clipping, baseline-alignment, and
  horizon caveats of [`pd-el-integration`](bank_4_pd-el-integration.md)
  apply to each row equally. Check `zscore_clipped_share` per run on
  your own book.
- **Runs are independent.** Each scenario is a separate TRISK run;
  run-to-run differences come only from the target pathway because
  everything else is held fixed — keep it that way, or the panel stops
  being comparable.

## See also

- [`pd-el-integration`](bank_4_pd-el-integration.md) — the
  single-scenario integration and the P3a/P3b KPIs stacked here.
- [`sensitivity-analysis`](bank_3_sensitivity-analysis.md) — how PDs
  move across shock year, IAM, and ambition before EL translation.
- [`simple-portfolio-analysis`](bank_2_simple-portfolio-analysis.md) —
  the underlying portfolio runner.
- [`lgd-modelling`](bank_6_lgd-modelling.md) — populate downturn /
  stressed LGDs before running the pack.
