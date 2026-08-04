# Bank workflow 3: Sensitivity analysis (bank-impact view)

``` r

library(trisk.analysis)
library(magrittr)
```

## Setup

This vignette uses the bundled testdata to demonstrate sensitivity
analysis in three dimensions (shock year, IAM, ambition policy), each
read through a bank-impact lens: actual portfolio terms and EAD-weighted
sector aggregation.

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

**Where your portfolio enters the sensitivity analysis.** The sweep
itself varies *scenario parameters*, but it is anchored to **your
portfolio**: the `portfolio_ids` file is read below and reduced to
`portfolio_terms` (`company_id`, `term`, `exposure_value_usd`). Those
loan terms and exposures are what turn each parameter run into a
bank-specific, EAD-weighted result — so swapping in your own
`portfolio_ids` is what makes every chart below reflect *your* book. (No
`internal_pd` is needed here; the expected-loss translation lives in
[`pd-el-integration`](bank_4_pd-el-integration.md).)

``` r

assets_testdata             <- read.csv(system.file("testdata", "mock_assets.csv",             package = "trisk.analysis"))
scenarios_testdata          <- read.csv(system.file("testdata", "mock_scenarios.csv",          package = "trisk.analysis"))
financial_features_testdata <- read.csv(system.file("testdata", "mock_financial_features.csv", package = "trisk.analysis"))
ngfs_carbon_price_testdata  <- read.csv(system.file("testdata", "mock_ngfs_carbon_price.csv",  package = "trisk.analysis"))
portfolio_ids               <- read.csv(system.file("testdata", "mock_portfolio.csv",
                                                    package = "trisk.analysis"))

# TRISK echoes company_id back as a character key; read.csv infers integers for
# the bundled portfolio file. Coerce once here so every downstream join on
# `company_id` matches on type.
portfolio_ids$company_id <- as.character(portfolio_ids$company_id)

portfolio_terms <- portfolio_ids[, c("company_id", "term", "exposure_value_usd")]
```

## Why sensitivity

Climate stress-testing carries three layers of uncertainty a bank reader
cares about: **when** the shock arrives (`shock_year`), **whose model**
of the transition you trust (the IAM), and **how ambitious** the target
scenario is. This vignette sweeps each one and reads the result as a
change in the bank’s portfolio risk picture, not as an abstract model
output. These three are the focus here because they are scenario
choices, but the same machinery sweeps **any** model parameter —
including the financial assumptions such as the discount rate (see
*Sweeping any model parameter* below).

## Base run

``` r

run_params_base <- list(
  list(
    scenario_geography = "Global",
    baseline_scenario  = "NGFS2024GCAM_CP",
    target_scenario    = "NGFS2024GCAM_NZ2050",
    shock_year         = 2030
  )
)

sa_base <- run_trisk_sa(
  assets_data    = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data    = ngfs_carbon_price_testdata,
  run_params     = run_params_base
)
#> [1] "Starting the execution of 1 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 1 / 1 total runs"
#> [1] "All runs completed: 1 succeeded, 0 failed."

knitr::kable(head(sa_base$pd[, c("run_id", "company_id", "sector", "term",
                                 "pd_baseline", "pd_shock")]))
```

| run_id | company_id | sector | term | pd_baseline | pd_shock |
|:---|:---|:---|---:|---:|---:|
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 1 | 0.0028773 | 0.0160827 |
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 2 | 0.0276454 | 0.0695952 |
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 3 | 0.0623374 | 0.1193973 |
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 4 | 0.0960763 | 0.1599445 |
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 5 | 0.1263655 | 0.1930066 |
| d86bebf7-ad2e-4f38-bb91-2d57ff4e984c | 101 | Coal | 6 | 0.1530899 | 0.2204948 |

## Sweeping any model parameter

The dimensions swept below (`shock_year`, IAM, ambition) are scenario
choices, but [`run_trisk_sa()`](../reference/run_trisk_sa.md) is not
limited to them. Each entry in `run_params` is passed straight to
[`trisk.model::run_trisk_model()`](https://rdrr.io/pkg/trisk.model/man/run_trisk_model.html),
so you can vary **any** of its arguments and read the sensitivity the
same way. Beyond the scenario fields, that includes the financial and
valuation assumptions:

- `discount_rate` — DCF discount rate on dividends
- `risk_free_rate` — risk-free rate in the Merton PD model
- `growth_rate` — terminal growth rate of profits
- `div_netprofit_prop_coef` — dividend pass-through coefficient
- `carbon_price_model`, `market_passthrough_power`,
  `market_passthrough_primary` — carbon-tax pathway and the sector-level
  shares of the tax the firm passes to customers (Power vs
  primary/upstream sectors)

Define a fixed scenario once, then vary a single parameter. Only the two
lines under “vary ONE parameter” change to sweep something else: set
`param` to any [`run_trisk_model()`](../reference/run_trisk_model.md)
argument and `values` to the grid you want.

``` r

# Hold one scenario fixed...
base_run <- list(
  scenario_geography = "Global",
  baseline_scenario  = "NGFS2024GCAM_CP",
  target_scenario    = "NGFS2024GCAM_NZ2050",
  shock_year         = 2030
)

# ...then vary ONE parameter (swap these two lines for risk_free_rate,
# growth_rate, carbon_price_model, ... and their values):
param  <- "discount_rate"
values <- c(0.07, 0.09, 0.11)

run_params <- lapply(values, function(v) modifyList(base_run, setNames(list(v), param)))

sa_param <- run_trisk_sa(
  assets_data    = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data    = ngfs_carbon_price_testdata,
  run_params     = run_params
)
#> [1] "Starting the execution of 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 1 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 2 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 3 / 3 total runs"
#> [1] "All runs completed: 3 succeeded, 0 failed."

# each run_id records the swept value
knitr::kable(sa_param$params[, c("run_id", param, "baseline_scenario", "target_scenario")])
```

| run_id | discount_rate | baseline_scenario | target_scenario |
|:---|---:|:---|:---|
| eaa01a53-d601-4af1-b421-ba0a97092f6b | 0.07 | NGFS2024GCAM_CP | NGFS2024GCAM_NZ2050 |
| 4a61f5c7-2a32-4422-83eb-879d938b26e8 | 0.09 | NGFS2024GCAM_CP | NGFS2024GCAM_NZ2050 |
| a8055eef-11ac-4487-b011-b8e81c6a6ccb | 0.11 | NGFS2024GCAM_CP | NGFS2024GCAM_NZ2050 |

A higher discount rate shrinks the present value of distant cash flows,
so it lowers both the baseline and the shock NPV. Because the transition
shock is a *difference* of two DCFs, much of that level effect cancels
and the shock magnitude moves less than the absolute NPVs — sweeping the
rate is how you confirm that for your own book. To sweep a different
parameter, change `param` and `values` — nothing else moves. The rest of
this vignette focuses on the three scenario dimensions.

## Convention: actual portfolio terms, EAD-weighted

Every plot below evaluates PD at each firm’s contractual loan term (from
`portfolio_terms`) and aggregates sector-level numbers as EAD-weighted
means. This matches the convention used by the integration pipeline
(`pipeline_trisk_pd_integration_bars` and siblings) and means the PDs
and EL deltas read here are directly comparable to those in
[`pd-el-integration`](bank_4_pd-el-integration.md) — no per-section
translation needed.

> **Caveat.** If a portfolio row has a contractual term beyond TRISK’s
> Merton grid (since the term grid is sized to the analysis horizon),
> the term join silently drops it. The helper below emits a warning
> naming the dropped `(company_id, term)` pairs so the omission is
> visible.

## Plot helpers

These three functions are defined inline in the vignette (not exported
from the package). Each one takes the long-format PD output of
[`run_trisk_sa()`](../reference/run_trisk_sa.md), attaches the bank’s
contractual portfolio terms, and produces a comparison plot of PD
difference (`pd_shock - pd_baseline`) per variant.

``` r

attach_portfolio_term <- function(sa_pd, portfolio_terms) {
  joined <- sa_pd %>%
    dplyr::inner_join(portfolio_terms, by = c("company_id", "term"))
  present <- dplyr::distinct(joined[, c("company_id", "term")])
  n_dropped <- nrow(portfolio_terms) - nrow(present)
  if (n_dropped > 0) {
    dropped <- dplyr::anti_join(portfolio_terms, present, by = c("company_id", "term"))
    warning("Dropped ", n_dropped, " portfolio row(s) whose term is outside the Merton grid: ",
            paste(dropped$company_id, dropped$term, sep = "/term=", collapse = ", "),
            call. = FALSE)
  }
  joined
}

label_by_variant <- function(sa_result, label_fn) {
  sa_result$pd %>%
    dplyr::left_join(sa_result$params, by = "run_id") %>%
    dplyr::mutate(variant = label_fn(.))
}

draw_pd_by_sector <- function(labelled_pd, portfolio_terms, variant_name,
                              palette_values = NULL) {
  agg <- labelled_pd %>%
    attach_portfolio_term(portfolio_terms) %>%
    dplyr::mutate(pd_difference = .data$pd_shock - .data$pd_baseline) %>%
    dplyr::group_by(.data$sector, .data$variant) %>%
    dplyr::summarise(
      # PD differences on this book are ~1e-4..1e-2; report on a linear basis-
      # points scale (x 1e4) so per-sector bar heights are visibly distinct.
      pd_difference_bps = stats::weighted.mean(.data$pd_difference,
                                               w = .data$exposure_value_usd,
                                               na.rm = TRUE) * 1e4,
      .groups = "drop"
    )
  p <- ggplot2::ggplot(agg, ggplot2::aes(x = .data$variant,
                                         y = .data$pd_difference_bps,
                                         fill = .data$variant)) +
    ggplot2::geom_col(width = 0.7) +
    ggplot2::facet_grid(. ~ sector, scales = "free_y") +
    ggplot2::scale_y_continuous(breaks = scales::breaks_pretty(n = 4)) +
    TRISK_PLOT_THEME_FUNC() +
    ggplot2::labs(x = variant_name, y = "EAD-weighted PD difference (bps)",
                  fill = variant_name,
                  title = paste("PD sensitivity to", variant_name, "by sector"),
                  subtitle = "Actual portfolio terms; EAD-weighted; linear bps scale, per-sector axes")
  if (!is.null(palette_values)) p <- p + ggplot2::scale_fill_manual(values = palette_values)
  return(p)
}

draw_pd_by_exposure <- function(labelled_pd, portfolio_terms, variant_name,
                                palette_values = NULL) {
  agg <- labelled_pd %>%
    attach_portfolio_term(portfolio_terms) %>%
    dplyr::mutate(firm = paste(.data$company_id, .data$sector, sep = "/"),
                  # linear basis points (x 1e4) so per-firm bars are legible
                  pd_difference_bps = (.data$pd_shock - .data$pd_baseline) * 1e4)
  p <- ggplot2::ggplot(agg, ggplot2::aes(x = .data$firm,
                                         y = .data$pd_difference_bps,
                                         fill = .data$variant)) +
    ggplot2::geom_col(position = ggplot2::position_dodge(width = 0.8), width = 0.7) +
    ggplot2::facet_grid(. ~ sector, scales = "free", space = "free_x") +
    ggplot2::scale_y_continuous(breaks = scales::breaks_pretty(n = 4)) +
    TRISK_PLOT_THEME_FUNC() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 45, hjust = 1)) +
    ggplot2::labs(x = "Firm / sector", y = "PD difference (bps)",
                  fill = variant_name,
                  title = paste("Per-exposure PD sensitivity to", variant_name),
                  subtitle = "Actual portfolio terms; linear bps scale, per-sector axes")
  if (!is.null(palette_values)) p <- p + ggplot2::scale_fill_manual(values = palette_values)
  return(p)
}
```

A small palette shared across the three dimension sections so the same
variant index gets the same colour everywhere:

``` r

TRAJ_PALETTE <- c("#1b324f", "#00c082", "#ff9623")  # matches plot_multi_trajectories()
```

## Shock year

What happens to portfolio PD when the policy shock hits earlier or
later? This section sweeps `shock_year` across 2026 / 2030 / 2035,
holding the scenario pair fixed at NGFS2024GCAM CP vs NZ2050.

``` r

run_params_shockyear <- list(
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_NZ2050",
       shock_year         = 2026),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_NZ2050",
       shock_year         = 2030),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_NZ2050",
       shock_year         = 2035)
)

sa_shockyear <- run_trisk_sa(
  assets_data    = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data    = ngfs_carbon_price_testdata,
  run_params     = run_params_shockyear
)
#> [1] "Starting the execution of 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 1 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 2 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 3 / 3 total runs"
#> [1] "All runs completed: 3 succeeded, 0 failed."

pd_shockyear <- label_by_variant(sa_shockyear,
  function(d) factor(d$shock_year, levels = c(2026, 2030, 2035)))
```

``` r

draw_pd_by_sector(pd_shockyear, portfolio_terms, "shock year",
                  palette_values = stats::setNames(TRAJ_PALETTE,
                                                   c("2026", "2030", "2035")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-8-1.png)

#### Advanced: per-firm view

``` r

draw_pd_by_exposure(pd_shockyear, portfolio_terms, "shock year",
                    palette_values = stats::setNames(TRAJ_PALETTE,
                                                     c("2026", "2030", "2035")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-9-1.png)

## IAM (integrated assessment model)

Same transition story, different model: NGFS2024 publishes its CP and
NZ2050 scenarios under three IAMs — GCAM, REMIND, and MESSAGE. Bank
readers who pick one IAM should know how their numbers move under the
other two.

> **Scope of the bundled IAM data.** The bundled mock scenarios carry
> all three IAMs (GCAM, REMIND, MESSAGE) for the CP baseline and the
> NZ2050 target, at Global geography across Coal, Oil & Gas and Power,
> 2023–2100 — real NGFS 2024 pathways under mock company data. The sweep
> therefore runs on the **full book**; no sector scoping is needed.

``` r

run_params_iam <- list(
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_NZ2050",
       shock_year         = 2030),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024REMIND_CP",
       target_scenario    = "NGFS2024REMIND_NZ2050",
       shock_year         = 2030),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024MESSAGE_CP",
       target_scenario    = "NGFS2024MESSAGE_NZ2050",
       shock_year         = 2030)
)

sa_iam <- run_trisk_sa(
  assets_data    = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data    = ngfs_carbon_price_testdata,
  run_params     = run_params_iam
)
#> [1] "Starting the execution of 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 1 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 2 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 3 / 3 total runs"
#> [1] "All runs completed: 3 succeeded, 0 failed."

pd_iam <- label_by_variant(sa_iam, function(d) {
  iam <- sub("^NGFS2024([A-Z]+)_.*", "\\1", d$baseline_scenario)
  factor(iam, levels = c("GCAM", "REMIND", "MESSAGE"))
})
```

``` r

draw_pd_by_sector(pd_iam, portfolio_terms, "IAM",
                  palette_values = stats::setNames(TRAJ_PALETTE,
                                                   c("GCAM", "REMIND", "MESSAGE")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-11-1.png)

#### Advanced: per-firm view

``` r

draw_pd_by_exposure(pd_iam, portfolio_terms, "IAM",
                    palette_values = stats::setNames(TRAJ_PALETTE,
                                                     c("GCAM", "REMIND", "MESSAGE")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-12-1.png)

## Ambition policy

Same IAM (GCAM), different target stringency: how does the PD signal
change across Net Zero 2050, Below 2°C, and Delayed Transition, each
measured against Current Policies as the baseline?

``` r

run_params_ambition <- list(
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_NZ2050",
       shock_year         = 2030),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_B2DS",
       shock_year         = 2030),
  list(scenario_geography = "Global",
       baseline_scenario  = "NGFS2024GCAM_CP",
       target_scenario    = "NGFS2024GCAM_DT",
       shock_year         = 2030)
)

sa_ambition <- run_trisk_sa(
  assets_data    = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data    = ngfs_carbon_price_testdata,
  run_params     = run_params_ambition
)
#> [1] "Starting the execution of 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 1 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 2 / 3 total runs"
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk. 
#> [1] "Done 3 / 3 total runs"
#> [1] "All runs completed: 3 succeeded, 0 failed."

pd_ambition <- label_by_variant(sa_ambition, function(d) {
  ambition <- sub("^NGFS2024GCAM_(.*)$", "\\1", d$target_scenario)
  factor(ambition, levels = c("NZ2050", "B2DS", "DT"))
})
```

``` r

draw_pd_by_sector(pd_ambition, portfolio_terms, "ambition policy",
                  palette_values = stats::setNames(TRAJ_PALETTE,
                                                   c("NZ2050", "B2DS", "DT")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-14-1.png)

#### Advanced: per-firm view

``` r

draw_pd_by_exposure(pd_ambition, portfolio_terms, "ambition policy",
                    palette_values = stats::setNames(TRAJ_PALETTE,
                                                     c("NZ2050", "B2DS", "DT")))
```

![](bank_3_sensitivity-analysis_files/figure-html/unnamed-chunk-15-1.png)

## What this means for the bank

The sections above show how raw PD shifts under different design
choices. The bank-impact question — how those shifts translate into
**expected-loss basis points** on your actual portfolio — needs your
`internal_pd` and is answered in
[`pd-el-integration`](bank_4_pd-el-integration.md), which recombines the
TRISK shock with your internal PD and reports the EL bps KPI
(`EL / EAD`).

Run that integration on whichever variant you care about here — a given
shock year, IAM, ambition tier, or model parameter — to get its
bank-impact summary in basis points. Keeping the integration in one
place is deliberate: this vignette stays focused on *how results move*,
and `pd-el-integration` owns *how that becomes expected loss*. To run
that translation across a whole scenario suite at once — one KPI row per
scenario, committee-ready —
[`scenario-kpi-pack`](bank_5_scenario-kpi-pack.md) wraps exactly that
loop.

## See also

- [`getting-started`](getting-started.md) — the reading-path entry
  point.
- [`simple-portfolio-analysis`](bank_2_simple-portfolio-analysis.md) —
  how the underlying TRISK runs that feed this analysis are produced.
- [`pd-el-integration`](bank_4_pd-el-integration.md) — the full PD/EL
  integration methodology and the EL bps KPI for any variant you sweep
  here.
