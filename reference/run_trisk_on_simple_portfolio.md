# Run TRISK Model on Simple Portfolio

Runs the TRISK model on a simple portfolio that has only `company_id`,
`company_name`, `exposure_value_usd`, `term`, and `loss_given_default`.
In this company-level shape no `country_iso2` is required; companies are
matched to assets by `company_id` across all countries. Reuses the same
TRISK run and join logic as
[`run_trisk_on_portfolio`](run_trisk_on_portfolio.md), with join keys
`company_id` and `term`.

If the portfolio is already technology-resolved (it additionally carries
non-NA `sector`, `technology` and `country_iso2` on every row),
`country_iso2` becomes required (it keys the technology-grain asset
match), and each loan row is matched, joined and exposure-allocated AT
its own `(sector, technology)` grain: the join keys also include
`sector`/`technology` and the debtor exposure is split across its
technologies by baseline-NPV share
([`add_exposure_share_from_npv_row_level`](add_exposure_share_from_npv_row_level.md)).
This keeps expected loss distinct across a debtor's technologies instead
of collapsing it to one value.

## Usage

``` r
run_trisk_on_simple_portfolio(
  assets_data,
  scenarios_data,
  financial_data,
  carbon_data,
  portfolio_data,
  baseline_scenario,
  target_scenario,
  ...
)
```

## Arguments

- assets_data:

  Data frame containing asset information.

- scenarios_data:

  Data frame containing scenario information.

- financial_data:

  Data frame containing financial information.

- carbon_data:

  Data frame containing carbon price information.

- portfolio_data:

  Data frame with columns `company_id`, `company_name`,
  `exposure_value_usd`, `term`, `loss_given_default` (see
  [`check_portfolio_simple`](check_portfolio_simple.md)). Basel mapping:
  `exposure_value_usd` = EAD (exposure at default; equals the drawn
  amount as no undrawn/CCF is modelled), `loss_given_default` = LGD,
  `term` = effective maturity M (years), used as the PD-lookup horizon.

- baseline_scenario:

  String specifying the name of the baseline scenario.

- target_scenario:

  String specifying the name of the shock scenario.

- ...:

  Additional arguments forwarded to
  [`run_trisk_model`](https://rdrr.io/pkg/trisk.model/man/run_trisk_model.html).
  The forwarded arguments and their defaults are:

  - `scenario_geography` (default `"Global"`): region(s) to compute
    results for.

  - `carbon_price_model` (default `"no_carbon_tax"`): NGFS carbon-price
    pathway ("no_carbon_tax" to skip).

  - `risk_free_rate` (default `0.045`): risk-free rate used in the
    Merton PD model.

  - `discount_rate` (default `0.09`): DCF discount rate on dividends.

  - `growth_rate` (default `0.03`): terminal growth rate of profits.

  - `div_netprofit_prop_coef` (default `1`): dividend pass-through
    coefficient.

  - `shock_year` (default `2030`): year the policy shock is applied.

  - `market_passthrough_power` (default `0.6`): share of the carbon tax
    passed to consumers in the Power sector.

  - `market_passthrough_primary` (default `0.9`): share of the carbon
    tax passed to consumers in primary/upstream sectors (e.g. Oil&Gas,
    Coal).

## Value

A named list with:

- `portfolio_results_tech_detail`: company/term/sector/technology-level
  details. Basel-aligned columns: `exposure_at_default` (EAD, the
  NPV-share allocated exposure), `lgd_weighted_exposure` (EAD\*LGD), and
  `expected_loss_*` (EL = EAD\*LGD\*PD).

- `portfolio_results`: portfolio-level results re-aggregated to
  input-row shape.
