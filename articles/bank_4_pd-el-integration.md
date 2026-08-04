# Bank workflow 4: PD and EL integration

``` r

library(trisk.analysis)
library(magrittr)
```

## PD and EL Integration

### Overview

TRISK recomputes probability of default (PD) from a Merton structural
credit model under a climate-transition shock. That model PD is **not**
directly comparable to the internal PD your institution already carries:
levels differ by calibration, rating philosophy, and point-in-time vs
through-the-cycle treatment. Only the *baseline-to-shock change* carries
portable meaning.

[`integrate_pd()`](../reference/integrate_pd.md) and
[`integrate_el()`](../reference/integrate_el.md) translate that TRISK
shift onto your own internal scale, using one of three methods
(`zscore`, the default; `absolute`; `relative`). This vignette covers
the maths, a worked numeric example, the input schema, the eight
pipeline plots/tables, and the limitations a credit-risk analyst should
keep in mind.

Audience: an analyst who already knows PD / EL / IFRS-9 but is new to
TRISK.

### Inputs

> **Input data — where your data goes.** TRISK needs **five inputs**:
> four that describe the world — **assets**, **scenarios**, **NGFS
> carbon price** and **financial features** — plus your **portfolio**.
> The main portfolio file is **`portfolio_ids`** (matched by
> `company_id`); `portfolio_names` and `portfolio_countries` are
> options. This workflow uses the `portfolio_ids_internal_pd` variant
> (the same file plus an `internal_pd` column). **The CSVs loaded below
> are placeholders** (bundled samples) — replace them with your own
> files. See [Inputs and outputs](bank_1_inputs-and-outputs.md) for
> [`setup_trisk_inputs()`](../reference/setup_trisk_inputs.md) and the
> `trisk_inputs/` folder convention.

#### Portfolio file schema

Integration needs the bank’s own PD per exposure, so it runs on the
augmented loan book `mock_portfolio_internal_pd.csv` — the same book as
`mock_portfolio.csv` (see
[simple-portfolio-analysis](bank_2_simple-portfolio-analysis.md)) plus a
mandatory `internal_pd` column. Loans are **company-level** (no `sector`
/ `technology` split — TRISK allocates that for you), and an obligor may
carry several loans at different terms.

| Column | Type | Meaning |
|----|----|----|
| `company_id` | int | Counterparty key; joins TRISK output to internal PD. |
| `company_name` | chr | Display label. |
| `exposure_value_usd` | dbl | Exposure / outstanding, USD. Used as the EAD basis. |
| `term` | int | Loan term in years. |
| `loss_given_default` | dbl | LGD as a fraction in `[0, 1]`. |
| `internal_pd` | dbl | Bank’s own PD per obligor, in `[0, 1]`. **Mandatory.** |

`internal_pd` is mandatory because integration is meaningless without a
bank number to integrate the TRISK shift into — the setup below fails
loudly if it is missing or out of range. Internal EL is **derived**, not
stored: `internal_el = EAD * LGD * internal_pd` (see the EL section).

``` r

assets_testdata    <- read.csv(system.file("testdata", "mock_assets.csv",    package = "trisk.analysis"))
scenarios_testdata <- read.csv(system.file("testdata", "mock_scenarios.csv", package = "trisk.analysis"))
fin_testdata       <- read.csv(system.file("testdata", "mock_financial_features.csv", package = "trisk.analysis"))
carbon_testdata    <- read.csv(system.file("testdata", "mock_ngfs_carbon_price.csv", package = "trisk.analysis"))
portfolio_ids_internal_pd <- read.csv(system.file("testdata", "mock_portfolio_internal_pd.csv",
                                                  package = "trisk.analysis"))

stopifnot(
  "Portfolio file must include an `internal_pd` column per exposure." =
    "internal_pd" %in% colnames(portfolio_ids_internal_pd),
  # No NAs allowed: an NA internal_pd would silently drop the obligor from the
  # aggregated internal-EL lookup later (stats::aggregate removes NA rows).
  "`internal_pd` values must be numeric in [0, 1], with no NAs." =
    is.numeric(portfolio_ids_internal_pd$internal_pd) &&
      !anyNA(portfolio_ids_internal_pd$internal_pd) &&
      all(portfolio_ids_internal_pd$internal_pd >= 0 &
          portfolio_ids_internal_pd$internal_pd <= 1)
)
```

#### The three integration methods

Let `p_int` be the internal PD, `p_base` the TRISK baseline PD, and
`p_shock` the TRISK shock PD for a given exposure. Each method returns
an *adjusted PD* `p_adj`, then
[`integrate_pd()`](../reference/integrate_pd.md) clips it to `[0, 1]`.

**Absolute** — add the raw PD shift onto the internal PD:

    p_adj = p_int + (p_shock - p_base)

- *When useful:* the simplest, most transparent option, and safe when
  baseline PDs can be zero (no division). Trade-off: large shifts can
  push `p_adj` outside a sensible range, where the final `[0, 1]` clip
  then bites.

**Relative** — scale the internal PD by the proportional shift:

    p_adj = p_int * (1 + (p_shock - p_base) / p_base)

- *When useful:* when the *proportional* move matters more than the
  absolute one — e.g. across exposures whose internal PD levels differ
  widely. Avoid it on zero-baseline rows: when `p_base = 0` it returns
  `p_int` unchanged and the shock signal is lost, so prefer `absolute`
  or `zscore` there.

**Z-score (default)** — recombine the three PDs in normal-quantile
(probit) space, using R’s
[`qnorm()`](https://rdrr.io/r/stats/Normal.html) (the standard-normal
quantile / inverse CDF) and
[`pnorm()`](https://rdrr.io/r/stats/Normal.html) (the CDF), with each PD
clipped to `[zscore_floor, zscore_cap]` before
[`qnorm()`](https://rdrr.io/r/stats/Normal.html):

    p_adj = pnorm( qnorm(p_int) + qnorm(p_shock) - qnorm(p_base) )

- *When useful:* the recommended default. It is zero-safe (via
  clipping), preserves the non-linear compression of PDs near the
  distribution tails, and behaves sensibly on sparse portfolios where
  Merton inputs drive some baseline PDs to underflow.

This is a **probit / Merton-style recombination of default thresholds**,
not the Basel IRB risk-weight formula. It adds the TRISK
shock-minus-baseline *distance-to-default* shift to the internal PD’s
implied default threshold, then maps back to a probability. It does
**not** invoke the Basel asset-correlation / Vasicek conditional-PD
capital formula — there is no correlation parameter and no supervisory
confidence level here.

The `zscore_floor` (default `1e-4`) and `zscore_cap` (default
`1 - 1e-4`) parameters bound the PDs before
[`qnorm()`](https://rdrr.io/r/stats/Normal.html), since
`qnorm(0) = -Inf` and `qnorm(1) = +Inf` would otherwise propagate
infinities. Widen the floor toward zero only if your internal PDs are
reliably calibrated that low; tighten it to de-sensitise the tails.

> **Watch the floor on underflow-prone books.** When a baseline (and
> shock) PD sits **below** `zscore_floor`, both clip to the floor and
> `qnorm(shock) - qnorm(baseline) = 0` — the shock signal is erased and
> the overlay reflects the clip bound, not the model. Merton baselines
> for investment-grade or short-horizon names routinely underflow well
> below `1e-4`. [`integrate_pd()`](../reference/integrate_pd.md) /
> [`integrate_el()`](../reference/integrate_el.md) now report
> `aggregate$zscore_clipped_share` (the fraction of rows clipped) and
> emit a warning when most of the book is clipped. If that share is
> high, prefer `method = "absolute"`, which adds the raw PD shift and is
> immune to underflow.
>
> The clip share can also bite from the **other bound**. Check it **per
> method** on the bundled mock book: the PD integration below does not
> clip at all — `zscore_clipped_share` is 0 — but the EL integration
> clips about a third of the technology rows **at the cap, not the
> floor**: [`integrate_el()`](../reference/integrate_el.md) carries an
> obligor’s *total* internal EL onto every one of its technology rows,
> so on the smaller rows the implied effective PD
> `internal_el / (EAD x LGD)` exceeds 1 and is pulled to the cap — the
> z-score anchor on those rows is the clip bound, not your number (a
> grain mismatch; see the *normalizer basis* caveat under Limitations).
> This stays silently below the 50% warning threshold, so inspect
> `result_el$aggregate$zscore_clipped_share` yourself and check *which*
> bound bit before choosing a remedy — `method = "absolute"` sidesteps
> the effective-PD transform entirely.

#### Worked example: one row through z-score

Take a single Oil&Gas exposure with `internal_pd = 0.025`, and suppose
TRISK returns `pd_baseline = 0.020` and `pd_shock = 0.060` for it. None
of the three values hit the clip bounds, so:

``` r

z_int  <- qnorm(0.025)   # internal
z_base <- qnorm(0.020)   # TRISK baseline
z_shk  <- qnorm(0.060)   # TRISK shock
p_adj  <- pnorm(z_int + z_shk - z_base)
round(c(z_internal = z_int, z_baseline = z_base, z_shock = z_shk,
        adjusted_pd = p_adj, adjustment_pp = (p_adj - 0.025) * 100), 4)
#>    z_internal    z_baseline       z_shock   adjusted_pd adjustment_pp 
#>       -1.9600       -2.0537       -1.5548        0.0720        4.7009
```

The probit shift `z_shk - z_base` is positive (the shock raises model
PD), so the recombined internal PD rises above 0.025 — a worsening,
which the plots below render red.

### Minimal example

#### Run TRISK on the portfolio

The `internal_pd` column rides along on the standard portfolio schema;
we keep it as a separate lookup table to feed into
[`integrate_pd()`](../reference/integrate_pd.md). We run the bank entry
point —
[`run_trisk_on_simple_portfolio()`](../reference/run_trisk_on_simple_portfolio.md)
— on the company-level loan book and use its per-technology detail as
the analysis frame:

``` r

portfolio_simple <- portfolio_ids_internal_pd[, c(
  "company_id", "company_name", "exposure_value_usd", "term", "loss_given_default"
)]

simple_results <- run_trisk_on_simple_portfolio(
  assets_data        = assets_testdata,
  scenarios_data     = scenarios_testdata,
  financial_data     = fin_testdata,
  carbon_data        = carbon_testdata,
  portfolio_data     = portfolio_simple,
  baseline_scenario  = "NGFS2024GCAM_CP",
  target_scenario    = "NGFS2024GCAM_NZ2050",
  scenario_geography = "Global"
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
# Expose the NPV-share-allocated exposure as `exposure_value_usd` so the
# EAD-weighted plots and aggregates can use it (the simple runner stores the
# allocated exposure as `exposure_at_default`).
analysis_data <- simple_results$portfolio_results_tech_detail |>
  dplyr::mutate(exposure_value_usd = exposure_at_default)

# The internal_pd lookup used throughout the rest of the vignette. Two details:
# (1) internal PD is an *obligor* attribute, but the book holds one row per
#     loan — Rhenus Energie carries two loans — so de-duplicate to one row per
#     company_id (integrate_pd() fails loudly on duplicate keys);
# (2) TRISK returns company_id as character, so coerce the lookup key to match
#     and keep the join on like types (read.csv reads it as integer).
internal_pd_lookup <- unique(portfolio_ids_internal_pd[, c("company_id", "internal_pd")])
internal_pd_lookup$company_id <- as.character(internal_pd_lookup$company_id)
```

| company_id | sector | technology | term | pd_baseline | pd_shock | net_present_value_baseline | net_present_value_shock |
|:---|:---|:---|---:|---:|---:|---:|---:|
| 101 | Coal | Coal | 3 | 0.0623374 | 0.1193973 | 97528861 | 42910542 |
| 101 | Power | CoalCap | 3 | 0.0623374 | 0.0864233 | 28130929 | 2219614 |
| 101 | Power | GasCap | 3 | 0.0623374 | 0.0864233 | 0 | 0 |
| 101 | Power | RenewablesCap | 3 | 0.0623374 | 0.0864233 | 20595776 | 33227226 |
| 102 | Power | CoalCap | 2 | 0.1404162 | 0.2335426 | 311771227 | 43509747 |
| 102 | Power | GasCap | 2 | 0.1404162 | 0.2335426 | 1119222079 | 356818766 |

##### Reproducibility: the run audit trail

The runner attaches a `trisk_run_meta` attribute to its output — the
scenario pair, `run_id`, every argument forwarded to the TRISK model,
and the versions of `trisk.analysis` and `trisk.model`. Capture it
alongside your results so a run can be reproduced and defended in model
validation:

``` r

run_meta <- attr(simple_results, "trisk_run_meta")
str(run_meta)
#> List of 6
#>  $ baseline_scenario: chr "NGFS2024GCAM_CP"
#>  $ target_scenario  : chr "NGFS2024GCAM_NZ2050"
#>  $ run_id           : chr "edc3897a-b895-4acc-8f55-4f7bd4375675"
#>  $ trisk_args       :List of 1
#>   ..$ scenario_geography: chr "Global"
#>  $ package_versions : Named chr [1:2] "1.2.3" "2.7.0"
#>   ..- attr(*, "names")= chr [1:2] "trisk.analysis" "trisk.model"
#>  $ created_at       : POSIXct[1:1], format: "2026-08-04 19:24:48"
```

#### Integrate PD — three methods

``` r

result_abs <- integrate_pd(analysis_data,
                           internal_pd = internal_pd_lookup,
                           method      = "absolute")
result_rel <- integrate_pd(analysis_data,
                           internal_pd = internal_pd_lookup,
                           method      = "relative")
# zscore is the default; explicit here for clarity.
result_zs  <- integrate_pd(analysis_data,
                           internal_pd = internal_pd_lookup,
                           method      = "zscore")
```

| company_id | sector | internal_pd | pd_baseline | pd_shock | trisk_adjusted_pd | pd_adjustment |
|:---|:---|---:|---:|---:|---:|---:|
| 101 | Coal | 0.02 | 0.0623374 | 0.1193973 | 0.0449136 | 0.0249136 |
| 101 | Power | 0.02 | 0.0623374 | 0.0864233 | 0.0299575 | 0.0099575 |
| 101 | Power | 0.02 | 0.0623374 | 0.0864233 | 0.0299575 | 0.0099575 |
| 101 | Power | 0.02 | 0.0623374 | 0.0864233 | 0.0299575 | 0.0099575 |
| 102 | Power | 0.03 | 0.1404162 | 0.2335426 | 0.0630613 | 0.0330613 |
| 102 | Power | 0.03 | 0.1404162 | 0.2335426 | 0.0630613 | 0.0330613 |

You can also override internal PDs on the fly — pass a numeric vector of
length `nrow(analysis_data)` (or an alternate lookup) for a sanity-check
stress:

``` r

flat_internal <- rep(0.03, nrow(analysis_data))
result_custom <- integrate_pd(analysis_data,
                              internal_pd = flat_internal,
                              method      = "zscore")
```

#### Integrate EL

[`integrate_el()`](../reference/integrate_el.md) needs
`expected_loss_baseline` / `expected_loss_shock`, which the simple
runner already emits in its per-technology detail (`EAD * LGD * PD`).
For the bank’s internal EL we use the same identity on the company-level
loan book: `internal_el = EAD * LGD * internal_pd`.

``` r

# EL is additive, so an obligor's internal EL is the sum over its loans
# (Rhenus Energie has two): compute EAD * LGD * internal_pd per loan, then
# aggregate to one row per company_id — the same obligor grain as the PD lookup.
internal_el_lookup <- portfolio_ids_internal_pd[, c(
  "company_id", "exposure_value_usd", "loss_given_default", "internal_pd"
)]
internal_el_lookup$company_id <- as.character(internal_el_lookup$company_id)
# Positive magnitude, matching the package-wide EL convention.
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

result_el <- integrate_el(
  analysis_data,
  internal_el = internal_el_lookup[, c("company_id", "internal_el")]
)
# default method is "zscore": effective-PD probit recombination, zero-safe.
```

### Interpretation

#### EL sign convention, LGD, EAD, horizon

- **EL sign convention.** All `expected_loss_*` columns and all three
  [`integrate_el()`](../reference/integrate_el.md) methods store EL as a
  **positive magnitude**. Direction lives in the *adjustment*, not the
  level: a **positive** EL adjustment means **more** expected loss =
  worse = rendered **red**; a **negative** adjustment means less loss =
  better = **green**. The PD adjustment follows the same rule (positive
  = PD rose = red).
- **EAD.** The `exposure_at_default` column is the Basel **exposure at
  default**: the simple runner sets it to each loan’s
  NPV-share-allocated exposure — the gross exposure *before* the LGD
  haircut (LGD is a fraction *of* EAD). The LGD-weighted exposure is a
  separate column,
  `lgd_weighted_exposure = exposure_at_default * loss_given_default` (=
  EAD × LGD). Every `expected_loss_*` column is
  `exposure_at_default * loss_given_default * pd` (= EAD × LGD × PD).
  The EL zscore method uses `lgd_weighted_exposure` as its denominator
  when present, otherwise reconstructs it as
  `exposure_value_usd * loss_given_default`.
- **LGD.** `loss_given_default` is the fraction lost on default, in
  `[0, 1]`, and is a fraction *of* EAD. Expected loss is the Basel
  product `EL = EAD × LGD × PD` (=
  `exposure_at_default * loss_given_default * pd`). The EL zscore method
  back-transforms EL to an effective PD via
  `|EL| / lgd_weighted_exposure` (= `|EL| / (EAD × LGD)`), recombines in
  probit space, then re-scales — so LGD enters through that denominator.
- **Horizon.** TRISK PDs here are **term-structured** to the loan `term`
  (multi-year), not a 12-month point-in-time PD. Treat the integrated
  PD/EL as a **lifetime / multi-year** quantity, closer in spirit to an
  IFRS-9 Stage 2/3 lifetime ECL input than to a 12-month regulatory PD.
  Do not feed it directly into a 12-month-PD slot without
  re-annualising.

#### The eight pipeline artefacts

The pipeline ships eight ready-made plots/tables. Each has a one-line
“when to use”.

**N1 — PD method comparison.** The three methods overlaid: a black tick
for the internal PD, a coloured shape per method for its adjusted PD.
Wide spread means the choice of method moves the number a lot. *When to
use: the methodology choice is on the table (committee review, regulator
pushback). Tight clustering means picking a method is a non-decision.*

``` r

pipeline_trisk_pd_method_comparison(analysis_data,
                                     internal_pd = internal_pd_lookup)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-11-1.png)

On sparse portfolios, `granularity = "firm"` and `scale = "pseudo_log"`
open up the per-firm picture when sector aggregation or Merton underflow
collapses everything against the axis:

``` r

pipeline_trisk_pd_method_comparison(
  analysis_data,
  internal_pd = internal_pd_lookup,
  granularity = "firm",
  scale       = "pseudo_log"
)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-12-1.png)

**N2 — PD waterfall.** Per-sector decomposition: Internal -\> signed
Adjustment -\> Adjusted. The middle bar flips fill on sign (red worsens,
green improves), so the “before, change, after” reads at a glance. *When
to use: non-quantitative audiences read waterfalls faster than grouped
bars; the message is “how much does integration move PD”.*

``` r

pipeline_trisk_pd_waterfall(result_zs)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-13-1.png)

**P1 — PD integration bars.** Four bars per group: Internal PD, TRISK
Baseline, TRISK Shock, TRISK-Adjusted PD. The gap between Internal and
Adjusted is the integration effect; Baseline and Shock show where the
model itself moved. *When to use: first plot to show a counterparty —
“what happens to my PDs if I integrate TRISK?” Supports
`granularity = "firm"` / `scale = "pseudo_log"`.*

``` r

pipeline_trisk_pd_integration_bars(result_zs)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-14-1.png)

The levels view shows *where* the PDs sit, but the adjustment is only a
few bps on a ~2% level, so the four bars look near-identical. The
`view = "delta"` variant plots the signed TRISK adjustment (adjusted
minus internal) in bps on a linear axis, red where TRISK worsens risk
and green where it improves it — read the delta view, not the levels
view, when judging materiality.

``` r

pipeline_trisk_pd_integration_bars(result_zs, view = "delta")
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-15-1.png)

``` r

pipeline_trisk_pd_integration_bars(
  result_zs,
  granularity = "firm",
  scale       = "pseudo_log"
)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-16-1.png)

**P2 — EL adjustment bars.** Horizontal bars of the signed EL delta
(Adjusted minus Internal) by sector. Red = integration says expect
**more** loss than your own model; green = less. Levels are not on this
plot — only the adjustment. *When to use: the question is sign and
magnitude of EL impact by sector — “where does TRISK think you’re
under-reserving?”*

``` r

pipeline_trisk_el_adjustment_bars(result_el)
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-17-1.png)

**P3a — PD KPI table.** One-row portfolio summary: weighted internal PD,
weighted adjusted PD, the adjustment in pp, and direction. *When to use:
top of a report or first slide; portfolio-level headline only.*

``` r

pipeline_trisk_pd_kpi_table(result_zs$aggregate)
```

| Total Exposure (USD) | Weighted Internal PD | Weighted Adjusted PD | Weighted PD Adjustment (pp) | Adjustment % |
|---:|---:|---:|---:|---:|
| 165.10M | 1.999% | 3.774% | +1.774 pp | 88.740% |

**P3b — EL KPI table.** One-row EL summary. The headline bps metric is
the **adjusted EL level as a loss rate**: `Adjusted EL / exposure` in
bps (`el_adjusted_bps`) — the total expected-loss rate of the shocked
book. The **climate overlay (delta)**, `EL adjustment / exposure`
(`el_adjustment_bps`), is shown as a secondary column: it isolates the
marginal effect of the transition scenario. Both use *notional* exposure
(EAD) as the denominator: dividing by `lgd_weighted_exposure` (= EAD ×
LGD) would instead yield PD-in-bps, not a loss rate. *When to use: same
as P3a but for EL; lead with the adjusted EL level, then point to the
delta to attribute how much of it is climate.*

``` r

pipeline_trisk_el_kpi_table(result_el$aggregate)
```

| Total Exposure (USD) | Total Internal EL | Total Adjusted EL | EL Adjustment | Adjusted EL (bps) | EL/exposure delta (bps) |
|---:|---:|---:|---:|---:|---:|
| 165.10M | 8.68M | 8.77M | 88.8K | 531.0 bps | 5.4 bps |

**P4 — EL sector breakdown.** One row per sector: exposure, internal EL,
adjusted EL, signed delta, direction arrow, and the adjusted EL level as
a loss rate (`Adjusted EL / exposure`, bps). Sits between P2 (deltas
only) and P3b (one number). *When to use: the reference table for any EL
discussion; the bps column makes sectors with different exposure
magnitudes comparable.*

``` r

pipeline_trisk_el_sector_breakdown_table(result_el$portfolio)
```

| sector | Direction | Count | Exposure | Internal EL | Adjusted EL | EL Adjustment | Adjusted EL (bps) |
|---:|---:|---:|---:|---:|---:|---:|---:|
| Coal | ↑ | 3 | 11.54M | 511.0K | 769.5K | 258.5K | 667.0 bps |
| Oil&Gas | ↑ | 4 | 29.88M | 759.7K | 1.53M | 773.9K | 513.2 bps |
| Power | ↓ | 27 | 123.68M | 7.41M | 6.46M | -943.5K | 522.6 bps |

**P5 — Counterparty watchlist.** Top movers by EL adjustment at obligor
level: one row per counterparty, ranked by *absolute* adjustment — a
large improvement ranks alongside a large deterioration, and the sign
still shows. The sector tables answer “where”; the watchlist answers
“which names do we act on”. *When to use: turning the sector story into
an action list — the first names to take to credit review or client
outreach.*

``` r

pipeline_trisk_counterparty_rank_table(result_el$portfolio, top_n = 5)
```

| Rank | Company | Sector | Positions | Exposure | Internal EL | Adjusted EL | EL Adjustment | Adjustment (bps) | Direction |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 102 — Rhenus Energie AG | Power | 10 | 40.00M | 4.80M | 3.71M | -1.09M | -272.9 bps | ↓ |
| 2 | 103 — Meridian Petroleum Plc | Multiple | 4 | 18.20M | 1.00M | 1.73M | 732.9K | 402.7 bps | ↑ |
| 3 | 104 — Boreal Offshore Energy ASA | Multiple | 3 | 21.60M | 388.8K | 679.9K | 291.1K | 134.8 bps | ↑ |
| 4 | 107 — Ganga Thermal Power Ltd.  | Multiple | 5 | 13.80M | 1.06M | 1.18M | 118.1K | 85.6 bps | ↑ |
| 5 | 101 — Vistula Power & Lignite SA | Multiple | 4 | 12.40M | 446.4K | 531.0K | 84.6K | 68.2 bps | ↑ |

**Reading order for a bank-facing report:** P3a + P3b (headline), then
N2 + P2 (the change story), then P1 + P4 (full reference levels), then
P5 for the names to escalate, and N1 only if the method choice is being
questioned.

#### Custom views

The pipeline plots cover the standard story; a couple of custom chunks
round it out. Expected loss by sector, baseline vs shock:

``` r

el_by_sector <- analysis_data %>%
  dplyr::group_by(sector) %>%
  dplyr::summarise(
    baseline = sum(.data$expected_loss_baseline, na.rm = TRUE),
    shock    = sum(.data$expected_loss_shock,    na.rm = TRUE),
    .groups  = "drop"
  ) %>%
  tidyr::pivot_longer(
    cols = c("baseline", "shock"), names_to = "scenario", values_to = "el"
  )

ggplot2::ggplot(el_by_sector,
                ggplot2::aes(x = sector, y = .data$el, fill = .data$scenario)) +
  ggplot2::geom_col(position = ggplot2::position_dodge(width = 0.8),
                    width = 0.7) +
  ggplot2::scale_y_continuous(labels = scales::label_number(scale = 1e-6, suffix = "M")) +
  ggplot2::scale_fill_manual(values = c(baseline = "#5D9324", shock = "#F53D3F")) +
  TRISK_PLOT_THEME_FUNC() +
  ggplot2::labs(x = "Sector", y = "Expected loss (USD, millions)",
                fill = "Scenario",
                title = "Expected loss by sector: baseline vs shock")
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-22-1.png)

Internal EL vs TRISK-Adjusted EL, per sector (both are positive
magnitudes):

``` r

el_compare_sector <- result_el$portfolio %>%
  dplyr::group_by(sector) %>%
  dplyr::summarise(
    `Internal EL`        = sum(.data$internal_el, na.rm = TRUE),
    `TRISK-Adjusted EL`  = sum(.data$trisk_adjusted_el, na.rm = TRUE),
    .groups              = "drop"
  ) %>%
  tidyr::pivot_longer(
    cols = c("Internal EL", "TRISK-Adjusted EL"),
    names_to = "el_type", values_to = "el"
  )

ggplot2::ggplot(el_compare_sector,
                ggplot2::aes(x = sector, y = .data$el, fill = .data$el_type)) +
  ggplot2::geom_col(position = ggplot2::position_dodge(width = 0.8),
                    width = 0.7) +
  ggplot2::scale_y_continuous(labels = scales::label_number(scale = 1e-6, suffix = "M")) +
  ggplot2::scale_fill_manual(values = c(`Internal EL` = "#BAB6B5",
                                        `TRISK-Adjusted EL` = "#AA2A2B")) +
  TRISK_PLOT_THEME_FUNC() +
  ggplot2::labs(x = "Sector", y = "Expected loss (USD, millions)",
                fill = "",
                title = "Internal EL vs TRISK-Adjusted EL by sector")
```

![](bank_4_pd-el-integration_files/figure-html/unnamed-chunk-23-1.png)

### From integrated EL to IFRS 9 inputs

#### Annualising the integrated PD

The integrated PDs above are **term-cumulative**: `trisk_adjusted_pd` is
the probability of default over the whole loan `term`, a lifetime
quantity. An IFRS 9 Stage 1 slot wants a **12-month** PD, so the
lifetime figure must be annualised first — feeding it in unconverted
overstates provisions. `pd_lifetime_to_annual(pd, term)` does the
conversion under a constant-hazard assumption. PD lives at the
company/sector grain (technologies within an obligor share it), so
collapse the per-technology rows with
[`distinct()`](https://dplyr.tidyverse.org/reference/distinct.html)
first:

``` r

pd_annual_tbl <- result_zs$portfolio %>%
  dplyr::distinct(
    .data$company_id, .data$company_name, .data$sector, .data$term,
    .data$internal_pd, .data$trisk_adjusted_pd
  ) %>%
  dplyr::mutate(
    internal_pd_annual = pd_lifetime_to_annual(.data$internal_pd, .data$term),
    adjusted_pd_annual = pd_lifetime_to_annual(.data$trisk_adjusted_pd, .data$term)
  )

knitr::kable(head(pd_annual_tbl), digits = 4)
```

| company_id | company_name | sector | term | internal_pd | trisk_adjusted_pd | internal_pd_annual | adjusted_pd_annual |
|:---|:---|:---|---:|---:|---:|---:|---:|
| 101 | Vistula Power & Lignite SA | Coal | 3 | 0.020 | 0.0449 | 0.0067 | 0.0152 |
| 101 | Vistula Power & Lignite SA | Power | 3 | 0.020 | 0.0300 | 0.0067 | 0.0101 |
| 102 | Rhenus Energie AG | Power | 2 | 0.030 | 0.0631 | 0.0151 | 0.0320 |
| 102 | Rhenus Energie AG | Power | 5 | 0.030 | 0.0486 | 0.0061 | 0.0099 |
| 103 | Meridian Petroleum Plc | Oil&Gas | 4 | 0.025 | 0.0630 | 0.0063 | 0.0161 |
| 103 | Meridian Petroleum Plc | Power | 4 | 0.025 | 0.0549 | 0.0063 | 0.0140 |

The annualised pair is directly comparable across loans of different
terms — the 2-year and 5-year Rhenus Energie loans now sit on the same
12-month scale.

#### SICR staging illustration

IFRS 9 moves an exposure to Stage 2 on a **significant increase in
credit risk** (SICR). What counts as “significant” is **bank policy** —
every institution sets its own thresholds, and nothing in this package
prescribes them. As an *illustration only*, the chunk below applies a
common doubling-plus-floor heuristic: flag a Stage 2 candidate when the
adjusted annual PD more than doubles the internal annual PD *and* the
absolute increase exceeds 50 bps (the floor keeps near-zero PDs from
tripping the ratio alone):

``` r

sicr_flags <- pd_annual_tbl %>%
  dplyr::mutate(
    pd_ratio = .data$adjusted_pd_annual / .data$internal_pd_annual,
    sicr = .data$adjusted_pd_annual > 2 * .data$internal_pd_annual &
      (.data$adjusted_pd_annual - .data$internal_pd_annual) > 0.005
  ) %>%
  dplyr::filter(.data$sicr) %>%
  dplyr::select(
    "company_name", "sector", "term",
    "internal_pd_annual", "adjusted_pd_annual", "pd_ratio"
  )

knitr::kable(sicr_flags, digits = 4)
```

| company_name | sector | term | internal_pd_annual | adjusted_pd_annual | pd_ratio |
|:---|:---|---:|---:|---:|---:|
| Vistula Power & Lignite SA | Coal | 3 | 0.0067 | 0.0152 | 2.2649 |
| Rhenus Energie AG | Power | 2 | 0.0151 | 0.0320 | 2.1201 |
| Meridian Petroleum Plc | Oil&Gas | 4 | 0.0063 | 0.0161 | 2.5554 |
| Meridian Petroleum Plc | Power | 4 | 0.0063 | 0.0140 | 2.2198 |
| Boreal Offshore Energy ASA | Oil&Gas | 3 | 0.0040 | 0.0125 | 3.1038 |
| Ganga Thermal Power Ltd. | Coal | 4 | 0.0071 | 0.0147 | 2.0778 |

Three caveats before this goes anywhere near a provisioning run. First,
the usual PIT/TTC mismatch: if your internal PD is through-the-cycle and
the TRISK overlay is scenario-conditional (point-in-time in spirit), the
ratio mixes calibration philosophies. Second, the annualisation assumes
a constant hazard over the term (see the horizon caveat below) — TRISK’s
PD curve is not flat, so the 12-month figure is an approximation. Third,
a real SICR test compares the lifetime PD **at origination** against the
lifetime PD **now**; comparing internal against adjusted instead treats
the climate overlay as the whole “change” in credit risk, which is a
proxy, not the IFRS 9 definition.

### Caveats / Limitations

- **PD level is not portable; only the shift is.** TRISK’s Merton PD
  level is calibration-specific. The integration deliberately transports
  the baseline-to-shock *change*, not TRISK’s absolute PD.
- **Baseline alignment (double-counting risk).** The overlay transports
  only TRISK’s baseline-to-shock *shift*, which assumes your
  `internal_pd` is neutral with respect to the transition baseline. If
  your internal PD already conditions on a macro / credit-cycle view
  that overlaps TRISK’s Current-Policies baseline, that baseline is
  partly counted twice. Confirm the scenario basis of your internal PD
  before integrating.
- **Zero-baseline rows lose signal under `relative`.** When
  `pd_baseline = 0` the relative method returns the internal PD
  unchanged. Use `absolute` or `zscore` if that matters for your book.
- **Clipping biases the extreme tails.** `zscore_floor` / `zscore_cap`
  bound PDs before [`qnorm()`](https://rdrr.io/r/stats/Normal.html).
  Values that should sit below the floor (or above the cap) are pulled
  in, so the recombination is approximate at the extremes.
- **Z-score is probit recombination, not Basel IRB.** It does not apply
  the Basel asset-correlation / Vasicek conditional-PD capital formula.
  There is no correlation parameter and no supervisory confidence level.
  Do not present its output as a regulatory capital number.
- **Horizon mismatch.** Integrated PD/EL is term-structured
  (multi-year), closer to lifetime ECL than to a 12-month regulatory PD.
  Re-annualise before using it in a 12-month slot —
  `pd_lifetime_to_annual(pd, term)` does this under a constant-hazard
  assumption (and
  [`pd_annual_to_lifetime()`](../reference/pd_annual_to_lifetime.md) is
  its inverse).
- **Static LGD (L1).** The transition shock moves PD and NPV, but
  `loss_given_default` is held constant — there is no downturn/stress
  LGD. EL changes here reflect PD/value effects only; if your framework
  uses scenario-conditional or downturn LGD, apply it separately —
  [`lgd-modelling`](bank_6_lgd-modelling.md) shows two methodologies and
  writes the re-populated portfolio file back for this workflow.
- **Geography filtering drops out-of-region assets (G1).** With
  `scenario_geography` other than `"Global"`, the model keeps only
  assets in the selected region(s); out-of-region assets are excluded
  from the run silently. Reconcile your input asset count against the
  results if you scope by geography.
- **EL zscore normalizer basis must match.** The effective-PD round-trip
  is only correct when the EL columns and the EAD×LGD denominator are on
  the same basis. When EAD is NPV-share-allocated (as the simple runner
  does), supply the matching `lgd_weighted_exposure` column rather than
  relying on the `exposure_value_usd * loss_given_default` fallback.
- **`internal_pd` must be in `[0, 1]` and joinable by `company_id`.**
  Unmatched `company_id`s fall back to `pd_baseline` with a warning;
  check the warning before trusting the result.

### See also

- `getting-started` — first run of TRISK end to end.
- `inputs-and-outputs` — the input files and output schema in detail.
- `simple-portfolio-analysis` — building and running a portfolio.
- `sensitivity-analysis` — varying scenarios and parameters.
- `scenario-kpi-pack` — this integration repeated across a scenario
  suite, stacked into a committee panel.
- `lgd-modelling` — populating downturn / PD-conditional LGDs for this
  workflow.
