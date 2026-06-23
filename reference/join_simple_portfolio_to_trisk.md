# Join simple portfolio to aggregated TRISK outputs

Joins the portfolio to the aggregated TRISK outputs. A company-level
(simple) portfolio keys only on `company_id` and `term`, so a single
loan fans out across the company's technologies (exposure is later split
by NPV share). A technology-resolved (row-level) portfolio that already
carries `sector`/`technology` ALSO keys on those columns, so each loan
row matches only its own `(sector, technology)` TRISK row. Keying on
them additionally prevents the silent `sector.x`/`sector.y` column
collision that previously collapsed expected loss to one value per
debtor.

## Usage

``` r
join_simple_portfolio_to_trisk(portfolio_data, trisk_agg)
```

## Arguments

- portfolio_data:

  Simple or technology-resolved portfolio.

- trisk_agg:

  Aggregated TRISK outputs.

## Value

Joined dataframe at company/term/lgd/sector/technology level.
