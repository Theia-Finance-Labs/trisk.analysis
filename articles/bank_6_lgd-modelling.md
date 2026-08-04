# Bank workflow 6: LGD modelling

``` r

library(trisk.analysis)
library(magrittr)
```

## Overview

TRISK holds `loss_given_default` **constant** through the transition
shock — the static-LGD limitation (L1) stated in
[`pd-el-integration`](bank_4_pd-el-integration.md). Every EL move you
have seen so far comes from PD and value effects only. If your framework
requires a downturn or scenario-conditional LGD, you populate it
*outside* the model and feed it back in.

This vignette does exactly that. The inputs are the same bundled files
as every other bank vignette; the **output is the portfolio input file
itself, with `loss_given_default` re-populated** by two methodologies:

- **Method A — policy downturn add-on.** A fixed supervisory-style
  add-on to the through-the-cycle LGD, capped. No model content; the
  add-on is a policy parameter your credit committee owns.
- **Method B — Frye–Jacobs PD-conditional LGD.** LGD rises with
  systematic default risk via the Frye–Jacobs (2012) function, which
  needs *no free parameters* beyond the long-run PD and LGD you already
  have — the stressed PD from the TRISK integration drives the LGD
  response.

The re-populated file drops straight back into
[`simple-portfolio-analysis`](bank_2_simple-portfolio-analysis.md) and
[`pd-el-integration`](bank_4_pd-el-integration.md); the last section
closes the loop and compares expected loss under all three LGD bases.

## Inputs

> **Input data — where your data goes.** TRISK needs **five inputs**:
> four that describe the world — **assets**, **scenarios**, **NGFS
> carbon price** and **financial features** — plus your **portfolio**.
> This workflow uses the `internal_pd` portfolio variant (Method B
> conditions on the integrated PD). **The CSVs loaded below are
> placeholders** (bundled samples) — replace them with your own files.
> See [Inputs and outputs](bank_1_inputs-and-outputs.md) for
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
```

## One TRISK run for the stressed PDs

Method B needs a stressed PD per loan. Run the standard pipeline once —
Current Policies vs Net Zero 2050, shock year 2030 — and integrate onto
the internal scale, exactly as in `pd-el-integration`:

``` r

res_base <- run_trisk_on_simple_portfolio(
  assets_data        = assets_testdata,
  scenarios_data     = scenarios_testdata,
  financial_data     = fin_testdata,
  carbon_data        = carbon_testdata,
  portfolio_data     = portfolio_simple,
  baseline_scenario  = "NGFS2024GCAM_CP",
  target_scenario    = "NGFS2024GCAM_NZ2050",
  scenario_geography = "Global",
  shock_year         = 2030
)
analysis_data <- res_base$portfolio_results_tech_detail |>
  dplyr::mutate(exposure_value_usd = .data$exposure_at_default)

internal_pd_lookup <- unique(portfolio_ids_internal_pd[, c("company_id", "internal_pd")])
internal_pd_lookup$company_id <- as.character(internal_pd_lookup$company_id)

result_zs <- integrate_pd(analysis_data, internal_pd = internal_pd_lookup)
```

`trisk_adjusted_pd` lives at the company × sector × term grain (a
multi-sector obligor carries one adjusted PD per sector). A loan needs
*one* stressed PD, so collapse to the loan grain (`company_id`, `term`)
with an EAD-weighted mean — the weighting choice is stated here because
it is a choice, not a given:

``` r

loan_stressed_pd <- result_zs$portfolio %>%
  dplyr::group_by(.data$company_id, .data$term) %>%
  dplyr::summarise(
    stressed_pd = stats::weighted.mean(.data$trisk_adjusted_pd,
                                       w = .data$exposure_at_default,
                                       na.rm = TRUE),
    .groups = "drop"
  )

knitr::kable(head(loan_stressed_pd), digits = 4)
```

| company_id | term | stressed_pd |
|:-----------|-----:|------------:|
| 101        |    3 |      0.0399 |
| 102        |    2 |      0.0631 |
| 102        |    5 |      0.0486 |
| 103        |    4 |      0.0586 |
| 104        |    3 |      0.0369 |
| 105        |    2 |      0.0586 |

## Method A — policy downturn add-on

The simplest downturn treatment: add a fixed number of LGD points to the
through-the-cycle LGD and cap the result. Both numbers are **policy
parameters** — the 10pp / 90% used here are illustrations, not
recommendations:

``` r

downturn_addon <- 0.10   # policy parameter: LGD points added in downturn
lgd_cap        <- 0.90   # policy parameter: maximum LGD after add-on

portfolio_lgd_downturn <- portfolio_ids_internal_pd
portfolio_lgd_downturn$loss_given_default <- pmin(
  portfolio_lgd_downturn$loss_given_default + downturn_addon, lgd_cap
)

knitr::kable(
  data.frame(
    company_name  = portfolio_ids_internal_pd$company_name,
    term          = portfolio_ids_internal_pd$term,
    lgd_base      = portfolio_ids_internal_pd$loss_given_default,
    lgd_downturn  = portfolio_lgd_downturn$loss_given_default
  ),
  digits = 2
)
```

| company_name                 | term | lgd_base | lgd_downturn |
|:-----------------------------|-----:|---------:|-------------:|
| Vistula Power & Lignite SA   |    3 |     0.45 |         0.55 |
| Rhenus Energie AG            |    2 |     0.40 |         0.50 |
| Rhenus Energie AG            |    5 |     0.40 |         0.50 |
| Meridian Petroleum Plc       |    4 |     0.55 |         0.65 |
| Boreal Offshore Energy ASA   |    3 |     0.50 |         0.60 |
| Kanto Minerals & Power Corp. |    2 |     0.60 |         0.70 |
| Nordlys Renewables ASA       |    5 |     0.35 |         0.45 |
| Ganga Thermal Power Ltd.     |    4 |     0.55 |         0.65 |
| Main-Franken Stadtwerke AG   |    3 |     0.42 |         0.52 |

## Method B — Frye–Jacobs PD-conditional LGD

Frye–Jacobs ties LGD to the same systematic factor that drives default:
when defaults rise, recoveries fall. Its appeal for a bank workflow is
that it is **parameter-free given quantities you already carry** — the
long-run PD and long-run LGD:

    k    = qnorm(PD_lr) - qnorm(PD_lr * LGD_lr)     # the "LGD risk index"
    cLGD = pnorm( qnorm(cPD) - k ) / cPD            # LGD conditional on stressed PD

`PD_lr` and `LGD_lr` are the long-run (through-the-cycle) PD and LGD —
here the portfolio’s `internal_pd` and `loss_given_default`. `cPD` is
the stressed PD — here the TRISK-integrated `stressed_pd` from above.
The function has two properties worth checking by hand:

- at `cPD = PD_lr` it returns exactly `LGD_lr` (no stress, no change);
- as `cPD` rises, `cLGD` rises toward 1 (stress lifts loss severity).

### Worked example: one loan through Frye–Jacobs

Take a loan with long-run PD 2%, long-run LGD 45%, and a stressed PD of
4.5%:

``` r

pd_lr  <- 0.020
lgd_lr <- 0.45
c_pd   <- 0.045

k     <- qnorm(pd_lr) - qnorm(pd_lr * lgd_lr)
c_lgd <- pnorm(qnorm(c_pd) - k) / c_pd
round(c(k = k, conditional_lgd = c_lgd,
        sanity_no_stress = pnorm(qnorm(pd_lr) - k) / pd_lr), 4)
#>                k  conditional_lgd sanity_no_stress 
#>           0.3119           0.4969           0.4500
```

The stressed PD (2% to 4.5%) lifts LGD from 45% to about 50% — a
moderate, monotone response, which is the Frye–Jacobs design point. The
`sanity` element reproduces the input LGD at zero stress.

### Apply to the book

``` r

frye_jacobs_lgd <- function(pd_lr, lgd_lr, c_pd) {
  # Guard the probit at the boundaries; PD_lr and LGD_lr are assumed in (0, 1).
  c_pd <- pmin(pmax(c_pd, 1e-6), 1 - 1e-6)
  k <- qnorm(pd_lr) - qnorm(pd_lr * lgd_lr)
  pmin(pnorm(qnorm(c_pd) - k) / c_pd, 1)
}

portfolio_lgd_fj <- portfolio_ids_internal_pd
portfolio_lgd_fj$company_id_chr <- as.character(portfolio_lgd_fj$company_id)
portfolio_lgd_fj <- merge(
  portfolio_lgd_fj,
  loan_stressed_pd,
  by.x = c("company_id_chr", "term"), by.y = c("company_id", "term"),
  all.x = TRUE
)
# A loan whose (company_id, term) fell out upstream — a term outside the Merton
# grid, an unmatched obligor — carries NA here. Without this guard it would
# silently vanish from (or corrupt) the deliverable file below.
stopifnot(
  "every loan needs a stressed PD; check the TRISK run for dropped (company_id, term) pairs" =
    !anyNA(portfolio_lgd_fj$stressed_pd)
)
portfolio_lgd_fj$loss_given_default <- frye_jacobs_lgd(
  pd_lr  = portfolio_lgd_fj$internal_pd,
  lgd_lr = portfolio_lgd_fj$loss_given_default,
  c_pd   = portfolio_lgd_fj$stressed_pd
)
stopifnot(
  "the re-populated LGD column must be complete before it is written out" =
    !anyNA(portfolio_lgd_fj$loss_given_default)
)

knitr::kable(
  portfolio_lgd_fj[order(portfolio_lgd_fj$company_id),
                   c("company_name", "term", "internal_pd", "stressed_pd",
                     "loss_given_default")],
  digits = 3, row.names = FALSE,
  caption = "loss_given_default now holds the Frye-Jacobs conditional LGD"
)
```

| company_name                 | term | internal_pd | stressed_pd | loss_given_default |
|:-----------------------------|-----:|------------:|------------:|-------------------:|
| Vistula Power & Lignite SA   |    3 |       0.020 |       0.040 |              0.489 |
| Rhenus Energie AG            |    2 |       0.030 |       0.063 |              0.449 |
| Rhenus Energie AG            |    5 |       0.030 |       0.049 |              0.431 |
| Meridian Petroleum Plc       |    4 |       0.025 |       0.059 |              0.598 |
| Boreal Offshore Energy ASA   |    3 |       0.012 |       0.037 |              0.556 |
| Kanto Minerals & Power Corp. |    2 |       0.035 |       0.059 |              0.629 |
| Nordlys Renewables ASA       |    5 |       0.008 |       0.007 |              0.347 |
| Ganga Thermal Power Ltd.     |    4 |       0.028 |       0.044 |              0.575 |
| Main-Franken Stadtwerke AG   |    3 |       0.010 |       0.011 |              0.425 |

loss_given_default now holds the Frye-Jacobs conditional LGD {.table}

## Output: the portfolio file, LGDs re-populated

The deliverable is the **same file schema you started from** — so it
feeds back into every other vignette unchanged. Keep the original column
set and write one file per methodology (shown into
[`tempdir()`](https://rdrr.io/r/base/tempfile.html) here; point
`out_dir` at your `trisk_inputs/` folder in practice):

``` r

input_cols <- colnames(portfolio_ids_internal_pd)
out_dir <- tempdir()

f_downturn <- file.path(out_dir, "portfolio_lgd_downturn.csv")
write.csv(portfolio_lgd_downturn[, input_cols], f_downturn, row.names = FALSE)

f_fj <- file.path(out_dir, "portfolio_lgd_frye_jacobs.csv")
write.csv(portfolio_lgd_fj[, input_cols], f_fj, row.names = FALSE)

basename(c(f_downturn, f_fj))
#> [1] "portfolio_lgd_downturn.csv"    "portfolio_lgd_frye_jacobs.csv"
head(read.csv(f_fj))
#>   company_id                 company_name exposure_value_usd term
#> 1        101   Vistula Power & Lignite SA           12400000    3
#> 2        102            Rhenus Energie AG           24700000    2
#> 3        102            Rhenus Energie AG           15300000    5
#> 4        103       Meridian Petroleum Plc           18200000    4
#> 5        104   Boreal Offshore Energy ASA           21600000    3
#> 6        105 Kanto Minerals & Power Corp.            8900000    2
#>   loss_given_default internal_pd
#> 1          0.4893284       0.020
#> 2          0.4492624       0.030
#> 3          0.4306383       0.030
#> 4          0.5983946       0.025
#> 5          0.5564459       0.012
#> 6          0.6291961       0.035
```

## Closing the loop: EL under the three LGD bases

Because expected loss is `EAD x LGD x PD`, the LGD basis scales the
whole EL story. Re-run the standard pipeline on each re-populated file
and compare the P3b headline — the same comparison a committee would ask
for after any LGD policy change:

``` r

el_kpis_for <- function(pf_file_or_df, label) {
  pf <- if (is.character(pf_file_or_df)) read.csv(pf_file_or_df) else pf_file_or_df
  pf_run <- pf[, c("company_id", "company_name", "exposure_value_usd",
                   "term", "loss_given_default")]

  res <- run_trisk_on_simple_portfolio(
    assets_data        = assets_testdata,
    scenarios_data     = scenarios_testdata,
    financial_data     = fin_testdata,
    carbon_data        = carbon_testdata,
    portfolio_data     = pf_run,
    baseline_scenario  = "NGFS2024GCAM_CP",
    target_scenario    = "NGFS2024GCAM_NZ2050",
    scenario_geography = "Global",
    shock_year         = 2030
  )
  ad <- res$portfolio_results_tech_detail |>
    dplyr::mutate(exposure_value_usd = .data$exposure_at_default)

  # Internal EL on the SAME LGD basis as the run, so the comparison is clean.
  iel <- pf
  iel$company_id <- as.character(iel$company_id)
  iel$internal_el_loan <- iel$exposure_value_usd * iel$loss_given_default * iel$internal_pd
  iel <- stats::aggregate(internal_el ~ company_id,
                          data = data.frame(company_id = iel$company_id,
                                            internal_el = iel$internal_el_loan),
                          FUN = sum)

  agg <- integrate_el(ad, internal_el = iel)$aggregate
  data.frame(
    `LGD basis`           = label,
    `Internal EL (USDm)`  = round(agg$total_el_internal / 1e6, 2),
    `Adjusted EL (USDm)`  = round(agg$total_el_adjusted / 1e6, 2),
    `Adjusted EL (bps)`   = round(agg$el_adjusted_bps, 1),
    `Overlay (bps)`       = round(agg$el_adjustment_bps, 1),
    check.names = FALSE
  )
}

lgd_panel <- rbind(
  el_kpis_for(portfolio_ids_internal_pd, "Base (through-the-cycle)"),
  el_kpis_for(f_downturn,                "Downturn add-on (+10pp, cap 90%)"),
  el_kpis_for(f_fj,                      "Frye-Jacobs PD-conditional")
)
```

``` r

rownames(lgd_panel) <- NULL
knitr::kable(lgd_panel, align = "lrrrr")
```

| LGD basis | Internal EL (USDm) | Adjusted EL (USDm) | Adjusted EL (bps) | Overlay (bps) |
|:---|---:|---:|---:|---:|
| Base (through-the-cycle) | 8.68 | 8.77 | 531.0 | 5.4 |
| Downturn add-on (+10pp, cap 90%) | 10.63 | 10.67 | 646.4 | 2.5 |
| Frye-Jacobs PD-conditional | 9.43 | 9.51 | 576.2 | 4.9 |

## Interpretation

- **LGD moves the level first.** Raising the LGD basis lifts internal
  and adjusted EL roughly in proportion — the loss *level*, the number
  provisioning cares about, is what the static-LGD default understates.
  The climate *overlay* (delta bps) also shifts, but second-order and
  not necessarily upward: the z-score recombination is nonlinear in the
  loss base, so a higher LGD can compress or amplify the delta depending
  on where each obligor’s effective PDs sit. Read the level row-by-row;
  treat the overlay column as scenario attribution, not as an LGD
  result.
- **Method A vs Method B is a governance choice.** The add-on is
  transparent and auditable but insensitive to the scenario; Frye–Jacobs
  responds to the scenario’s severity through the stressed PD, at the
  cost of a single-factor model assumption. Banks commonly run A for
  regulatory-style floors and B as a challenger.

## Caveats

- **Neither method is a compliant downturn-LGD estimate.** Regulatory
  downturn LGD requires institution-specific estimation on realised
  recoveries; Method A is a policy overlay and Method B a one-factor
  model. Treat both as scenario tooling, not capital inputs.
- **Frye–Jacobs assumptions.** A single systematic factor drives both
  default and recovery; `internal_pd` proxies the long-run PD and the
  portfolio LGD the long-run LGD. If your internal PD is point-in-time
  rather than through-the-cycle, `k` is mis-calibrated — the same
  PIT/TTC caveat as in `pd-el-integration`.
- **The stressed PD inherits integration caveats.** `stressed_pd` comes
  from the default z-score recombination, so its floor/clipping and
  baseline-alignment caveats carry through; the EAD-weighted collapse
  from sector to loan grain is a stated convention, not the only option.
- **Transition-specific severity channels are not modelled.** Collateral
  repricing under transition (e.g. stranded plant pledged as security)
  can move LGD independently of PD; neither method captures asset-level
  collateral effects.

## See also

- [`pd-el-integration`](bank_4_pd-el-integration.md) — the integration
  that produces the stressed PDs used by Method B, and the static-LGD
  caveat (L1) this vignette addresses.
- [`scenario-kpi-pack`](bank_5_scenario-kpi-pack.md) — run the
  re-populated portfolio through the scenario panel.
- [`simple-portfolio-analysis`](bank_2_simple-portfolio-analysis.md) —
  the runner the re-populated file feeds back into.
