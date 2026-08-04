# Bank workflow 1: Inputs and outputs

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

This vignette is the reference for *what TRISK consumes and what it
produces*. TRISK is a climate transition stress test: it compares each
company’s value and default risk under a baseline scenario against a
more ambitious (shock) scenario, so a credit analyst can see how a
low-carbon transition reprices a book of counterparties. To run it you
supply four reference datasets plus the model parameters; you get back
three result tables (NPV, PD, and company trajectories). The sections
below enumerate each input schema, show how to obtain production inputs,
run a minimal example on the bundled test data, and explain how to read
every output column.

## Inputs

> **Input data — where your data goes.** TRISK needs **five inputs**:
> four that describe the world — **assets**, **scenarios**, **NGFS
> carbon price** and **financial features** — plus your **portfolio**.
> The main portfolio file is **`portfolio_ids`** (matched by
> `company_id`); `portfolio_names` and `portfolio_countries` are
> options. **The CSVs loaded below are placeholders** (bundled samples)
> — replace them with your own files. Use
> [`setup_trisk_inputs()`](../reference/setup_trisk_inputs.md) to
> scaffold the `trisk_inputs/` folder with templates and samples (see
> *Setting up your input folder* below).

TRISK requires four reference datasets, bundled with `trisk.analysis` as
**mock data**: a fictional eight-obligor energy book derived from
production-shaped data, carrying real NGFS 2024 scenario pathways (GCAM,
REMIND and MESSAGE, Global geography). The companies and exposures are
invented; the pathway numbers are real. In production you swap these for
the downloaded inputs (see *Obtaining inputs* below) and for your own
portfolio file (a list of `company_id`s you hold exposure to, used
downstream to filter results).

| Input | Argument | Grain | Purpose |
|----|----|----|----|
| Assets | `assets_data` | company / asset / year | Physical production capacity and emissions |
| Scenarios | `scenarios_data` | scenario / sector / technology / year | Price and production pathways per climate scenario |
| Financial features | `financial_data` | company | Starting PD and balance-sheet ratios |
| NGFS carbon price | `carbon_data` | model / scenario / year | Optional carbon tax trajectories |
| Portfolio | (downstream) | company | The counterparties you hold; filters results |

Load the bundled mock datasets:

``` r

assets_testdata <- read.csv(system.file("testdata", "mock_assets.csv", package = "trisk.analysis"))
scenarios_testdata <- read.csv(system.file("testdata", "mock_scenarios.csv", package = "trisk.analysis"))
financial_features_testdata <- read.csv(system.file("testdata", "mock_financial_features.csv", package = "trisk.analysis"))
ngfs_carbon_price_testdata <- read.csv(system.file("testdata", "mock_ngfs_carbon_price.csv", package = "trisk.analysis"))
```

### Assets

Company production assets: capacity, technology, sector and location.
This is the physical exposure TRISK reprices.

- `company_id`, `company_name`: company identifiers.
- `asset_id`, `asset_name`: asset identifiers.
- `country_iso2`: ISO 3166-1 alpha-2 country code (or a
  scenario-geography label such as `Global`, as in the bundled mock
  data).
- `production_year`: year of the production record.
- `emission_factor`: emissions per unit of production.
- `technology`, `sector`: technology and production sector.
- `capacity`, `capacity_factor`: installed capacity and utilisation.
- `production_unit`: unit of production.

``` r

str(assets_testdata)
#> 'data.frame':    145 obs. of  12 variables:
#>  $ company_id     : int  101 101 101 101 101 101 101 101 101 101 ...
#>  $ company_name   : chr  "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" ...
#>  $ asset_id       : chr  "A101-1" "A101-1" "A101-1" "A101-1" ...
#>  $ country_iso2   : chr  "Global" "Global" "Global" "Global" ...
#>  $ asset_name     : chr  "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" ...
#>  $ production_year: int  2023 2024 2025 2026 2027 2023 2024 2025 2026 2027 ...
#>  $ emission_factor: num  1.67 1.68 1.67 1.69 1.72 ...
#>  $ technology     : chr  "Coal" "Coal" "Coal" "Coal" ...
#>  $ sector         : chr  "Coal" "Coal" "Coal" "Coal" ...
#>  $ capacity       : num  5146700 5022580 5195920 5023650 4551780 ...
#>  $ capacity_factor: int  1 1 1 1 1 1 1 1 1 1 ...
#>  $ production_unit: chr  "t coal" "t coal" "t coal" "t coal" ...
```

| company_id | company_name | asset_id | country_iso2 | asset_name | production_year | emission_factor | technology | sector | capacity | capacity_factor | production_unit |
|---:|:---|:---|:---|:---|---:|---:|:---|:---|---:|---:|:---|
| 101 | Vistula Power & Lignite SA | A101-1 | Global | Vistula Power & Lignite SA - Coal unit 1 | 2023 | 1.673296 | Coal | Coal | 5146700.00 | 1 | t coal |
| 101 | Vistula Power & Lignite SA | A101-1 | Global | Vistula Power & Lignite SA - Coal unit 1 | 2024 | 1.683052 | Coal | Coal | 5022580.00 | 1 | t coal |
| 101 | Vistula Power & Lignite SA | A101-1 | Global | Vistula Power & Lignite SA - Coal unit 1 | 2025 | 1.672399 | Coal | Coal | 5195920.00 | 1 | t coal |
| 101 | Vistula Power & Lignite SA | A101-1 | Global | Vistula Power & Lignite SA - Coal unit 1 | 2026 | 1.685019 | Coal | Coal | 5023650.00 | 1 | t coal |
| 101 | Vistula Power & Lignite SA | A101-1 | Global | Vistula Power & Lignite SA - Coal unit 1 | 2027 | 1.723253 | Coal | Coal | 4551780.00 | 1 | t coal |
| 101 | Vistula Power & Lignite SA | A101-2 | Global | Vistula Power & Lignite SA - CoalCap unit 2 | 2023 | 1.086123 | CoalCap | Power | 604.55 | 1 | MW |

### Scenarios

Price and production pathways per climate scenario. Each TRISK run picks
one baseline and one target scenario from this table.

- `scenario_geography`: region the pathway applies to.
- `scenario`, `scenario_pathway`, `scenario_type`: scenario name,
  pathway and type (baseline or shock).
- `sector`, `technology`, `technology_type`: technology classification
  (carbon or renewable).
- `scenario_year`: year of the pathway record.
- `scenario_price`, `price_unit`, `pathway_unit`: price and units.
- `scenario_capacity_factor`, `country_iso2_list`, `scenario_provider`:
  capacity factor, the countries the geography aggregates, and the
  IAM/source that produced the pathway.

``` r

str(scenarios_testdata)
#> 'data.frame':    5616 obs. of  14 variables:
#>  $ scenario                : chr  "NGFS2024GCAM_B2DS" "NGFS2024GCAM_B2DS" "NGFS2024GCAM_B2DS" "NGFS2024GCAM_B2DS" ...
#>  $ scenario_type           : chr  "target" "target" "target" "target" ...
#>  $ scenario_geography      : chr  "Global" "Global" "Global" "Global" ...
#>  $ sector                  : chr  "Coal" "Coal" "Coal" "Coal" ...
#>  $ technology              : chr  "Coal" "Coal" "Coal" "Coal" ...
#>  $ scenario_year           : int  2023 2024 2025 2026 2027 2028 2029 2030 2031 2032 ...
#>  $ price_unit              : chr  "$/tonnes" "$/tonnes" "$/tonnes" "$/tonnes" ...
#>  $ scenario_price          : num  62.1 62.9 63.7 64.1 64.6 ...
#>  $ pathway_unit            : chr  "EJ/yr" "EJ/yr" "EJ/yr" "EJ/yr" ...
#>  $ scenario_pathway        : num  165 163 162 152 141 ...
#>  $ technology_type         : chr  "carbontech" "carbontech" "carbontech" "carbontech" ...
#>  $ scenario_capacity_factor: num  1 1 1 1 1 1 1 1 1 1 ...
#>  $ country_iso2_list       : logi  NA NA NA NA NA NA ...
#>  $ scenario_provider       : chr  "NGFS2024GCAM" "NGFS2024GCAM" "NGFS2024GCAM" "NGFS2024GCAM" ...
```

| scenario | scenario_type | scenario_geography | sector | technology | scenario_year | price_unit | scenario_price | pathway_unit | scenario_pathway | technology_type | scenario_capacity_factor | country_iso2_list | scenario_provider |
|:---|:---|:---|:---|:---|---:|:---|---:|:---|---:|:---|---:|:---|:---|
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2023 | \$/tonnes | 62.14449 | EJ/yr | 164.84645 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2024 | \$/tonnes | 62.91357 | EJ/yr | 163.19418 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2025 | \$/tonnes | 63.68264 | EJ/yr | 161.54191 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2026 | \$/tonnes | 64.11960 | EJ/yr | 151.51419 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2027 | \$/tonnes | 64.55656 | EJ/yr | 141.48648 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2028 | \$/tonnes | 64.99351 | EJ/yr | 131.45876 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2029 | \$/tonnes | 65.43047 | EJ/yr | 121.43104 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2030 | \$/tonnes | 65.86743 | EJ/yr | 111.40332 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2031 | \$/tonnes | 66.11680 | EJ/yr | 106.93812 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2032 | \$/tonnes | 66.36617 | EJ/yr | 102.47292 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2033 | \$/tonnes | 66.61554 | EJ/yr | 98.00772 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2034 | \$/tonnes | 66.86491 | EJ/yr | 93.54252 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2035 | \$/tonnes | 67.11428 | EJ/yr | 89.07732 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2036 | \$/tonnes | 67.48523 | EJ/yr | 85.05729 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2037 | \$/tonnes | 67.85617 | EJ/yr | 81.03726 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2038 | \$/tonnes | 68.22711 | EJ/yr | 77.01722 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2039 | \$/tonnes | 68.59805 | EJ/yr | 72.99719 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2040 | \$/tonnes | 68.96899 | EJ/yr | 68.97716 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2041 | \$/tonnes | 69.85193 | EJ/yr | 65.33773 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2042 | \$/tonnes | 70.73486 | EJ/yr | 61.69831 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2043 | \$/tonnes | 71.61780 | EJ/yr | 58.05888 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2044 | \$/tonnes | 72.50073 | EJ/yr | 54.41945 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2045 | \$/tonnes | 73.38366 | EJ/yr | 50.78002 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2046 | \$/tonnes | 74.19801 | EJ/yr | 48.01154 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2047 | \$/tonnes | 75.01235 | EJ/yr | 45.24306 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2048 | \$/tonnes | 75.82669 | EJ/yr | 42.47458 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2049 | \$/tonnes | 76.64103 | EJ/yr | 39.70610 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2050 | \$/tonnes | 77.45538 | EJ/yr | 36.93761 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2051 | \$/tonnes | 78.50027 | EJ/yr | 36.06153 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2052 | \$/tonnes | 79.54515 | EJ/yr | 35.18544 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2053 | \$/tonnes | 80.59004 | EJ/yr | 34.30936 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2054 | \$/tonnes | 81.63493 | EJ/yr | 33.43327 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2055 | \$/tonnes | 82.67982 | EJ/yr | 32.55718 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2056 | \$/tonnes | 83.81036 | EJ/yr | 30.47496 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2057 | \$/tonnes | 84.94091 | EJ/yr | 28.39274 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2058 | \$/tonnes | 86.07145 | EJ/yr | 26.31052 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2059 | \$/tonnes | 87.20199 | EJ/yr | 24.22830 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2060 | \$/tonnes | 88.33254 | EJ/yr | 22.14608 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2061 | \$/tonnes | 89.58146 | EJ/yr | 20.81817 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2062 | \$/tonnes | 90.83039 | EJ/yr | 19.49026 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2063 | \$/tonnes | 92.07932 | EJ/yr | 18.16235 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2064 | \$/tonnes | 93.32825 | EJ/yr | 16.83444 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2065 | \$/tonnes | 94.57718 | EJ/yr | 15.50653 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2066 | \$/tonnes | 95.11567 | EJ/yr | 14.75758 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2067 | \$/tonnes | 95.65416 | EJ/yr | 14.00863 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2068 | \$/tonnes | 96.19265 | EJ/yr | 13.25969 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2069 | \$/tonnes | 96.73114 | EJ/yr | 12.51074 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2070 | \$/tonnes | 97.26963 | EJ/yr | 11.76179 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2071 | \$/tonnes | 98.66708 | EJ/yr | 11.29369 | carbontech | 1 | NA | NGFS2024GCAM |
| NGFS2024GCAM_B2DS | target | Global | Coal | Coal | 2072 | \$/tonnes | 100.06453 | EJ/yr | 10.82558 | carbontech | 1 | NA | NGFS2024GCAM |

### Financial features

Per-company starting financials. The `pd` here is the pre-stress
probability of default that TRISK shocks.

- `company_id`: company identifier.
- `pd`: starting probability of default.
- `net_profit_margin`, `debt_equity_ratio`, `volatility`: balance-sheet
  inputs to the valuation and Merton PD model.

``` r

str(financial_features_testdata)
#> 'data.frame':    8 obs. of  5 variables:
#>  $ company_id       : int  101 102 103 104 105 106 107 108
#>  $ pd               : num  0.00482 0.02547 0.01698 0.00318 0.02233 ...
#>  $ net_profit_margin: num  0.0484 0.0717 0.0275 0.0953 0.0539 ...
#>  $ debt_equity_ratio: num  0.5827 0.1645 2.7366 0.5301 0.0501 ...
#>  $ volatility       : num  0.355 0.859 0.132 0.236 1.242 ...
```

| company_id |        pd | net_profit_margin | debt_equity_ratio | volatility |
|-----------:|----------:|------------------:|------------------:|-----------:|
|        101 | 0.0048210 |         0.0484037 |         0.5826710 |  0.3552948 |
|        102 | 0.0254701 |         0.0716949 |         0.1645429 |  0.8586666 |
|        103 | 0.0169792 |         0.0275363 |         2.7365613 |  0.1315546 |
|        104 | 0.0031800 |         0.0952826 |         0.5301188 |  0.2355751 |
|        105 | 0.0223254 |         0.0539341 |         0.0501420 |  1.2415147 |
|        106 | 0.0049381 |         0.0716949 |         0.3886779 |  0.3094677 |

### NGFS carbon price

Optional carbon tax trajectories applied to company profits. Used only
when you select a `carbon_price_model` other than `no_carbon_tax`.

- `year`, `model`, `scenario`: carbon price record keys.
- `scenario_geography`, `variable`, `unit`: region and units.
- `carbon_tax`: tax amount per ton of CO2.

``` r

str(ngfs_carbon_price_testdata)
#> 'data.frame':    1376 obs. of  7 variables:
#>  $ year              : int  2015 2016 2017 2018 2019 2020 2021 2022 2023 2024 ...
#>  $ model             : chr  "GCAM 5.3+ NGFS" "GCAM 5.3+ NGFS" "GCAM 5.3+ NGFS" "GCAM 5.3+ NGFS" ...
#>  $ scenario          : chr  "B2DS" "B2DS" "B2DS" "B2DS" ...
#>  $ scenario_geography: chr  "Global" "Global" "Global" "Global" ...
#>  $ variable          : chr  "Price|Carbon" "Price|Carbon" "Price|Carbon" "Price|Carbon" ...
#>  $ unit              : chr  "US$2010/t CO2" "US$2010/t CO2" "US$2010/t CO2" "US$2010/t CO2" ...
#>  $ carbon_tax        : num  0 0 0 0 0 0 0 0 0 0 ...
```

| year | model | scenario | scenario_geography | variable | unit | carbon_tax |
|---:|:---|:---|:---|:---|:---|---:|
| 2015 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |
| 2016 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |
| 2017 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |
| 2018 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |
| 2019 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |
| 2020 | GCAM 5.3+ NGFS | B2DS | Global | Price&#124;Carbon | US\$2010/t CO2 | 0 |

### Setting up your input folder

Run this **once** to create a `trisk_inputs/` folder in your working
directory, pre-filled with blank templates and filled samples plus a
README:

``` r

setup_trisk_inputs()
```

It creates:

    trisk_inputs/
      README.md           # required files, column schemas, portfolio modes
      templates/          # blank, header-only CSVs to fill in
        assets.csv  scenarios.csv  ngfs_carbon_price.csv
        financial_features.csv  portfolio_ids.csv
      samples/            # the bundled example data, as a worked reference
        (same five files, filled)

> The folder lives in **your project directory**, never inside the
> installed package — the package library is read-only on many systems
> and is overwritten on every update, so your data must live in your own
> project.

Fill the templates (or copy a `samples/` file and edit it), save each as
`trisk_inputs/<input>.csv`, then point your reads at those files.

### Obtaining inputs

The test data above is small and fixed. For real analysis you need the
full production **scenarios** file (`scenarios.csv`); the other three
reference inputs (`assets`, `financial_features`, `ngfs_carbon_price`)
you supply yourself, starting from the bundled samples. There are **two
ways** to obtain `scenarios.csv` — use whichever your environment
allows.

**Option 1 — download (requires internet access).** If your machine can
reach our cloud storage,
[`download_trisk_inputs()`](../reference/download_trisk_inputs.md)
fetches `scenarios.csv` into a folder of your choice. The public
endpoint is:

``` r

print(
  paste0(trisk.analysis:::TRISK_DATA_INPUT_ENDPOINT, "/", trisk.analysis:::TRISK_DATA_S3_PREFIX)
)
#> [1] "https://storage.googleapis.com/crispy-public-data/trisk_inputs"
```

Run it like this (skipped here so the vignette has no network
dependency). It saves `scenarios.csv` into the folder you pass — point
it at your `trisk_inputs/` folder (see *Setting up your input folder*
above and [`setup_trisk_inputs()`](../reference/setup_trisk_inputs.md)):

``` r

trisk_inputs_folder <- file.path(".", "trisk_inputs")
if (!is_CRAN) {
  download_trisk_inputs(local_save_folder = trisk_inputs_folder, skip_confirmation = TRUE)
}
#> Download completed.
#> [1] TRUE
```

**Option 2 — offline (no internet access).** Banks often run TRISK on
locked-down machines that cannot reach external cloud storage. In that
case we share `scenarios.csv` with you **by email**; save the file you
receive into your `trisk_inputs/` folder as `trisk_inputs/scenarios.csv`
— the same location
[`download_trisk_inputs()`](../reference/download_trisk_inputs.md) would
write to — then read it directly. No download step is needed.

Once you have `scenarios.csv` (by either route) you read the CSVs the
same way as the test data. The production `scenarios.csv` covers many
more scenarios than the bundled sample: six providers (NGFS, WEO, IPR,
Oxford, GECO and the Mission Possible Partnership for steel), each with
one or more data vintages.

Scenario names encode provider, vintage and scenario,
e.g. `WEO2023_STEPS` is the IEA World Energy Outlook 2023 “Stated
Policies” baseline; `NGFS2024GCAM_NZ2050` is the NGFS 2024 “Net Zero
2050” target run on the GCAM integrated-assessment model. As a rule,
pick the baseline and target from the *same provider*.

The bundled scenarios already expose the valid baseline/target pairings
via
[`get_available_parameters()`](../reference/get_available_parameters.md)
(run here on the test data so it needs no network):

``` r

available_parameters <- get_available_parameters(scenarios_testdata)
```

| scenario_provider | scenario_geography | baseline_scenario | target_scenario |
|:---|:---|:---|:---|
| NGFS2024GCAM | Global | NGFS2024GCAM_CP | NGFS2024GCAM_B2DS |
| NGFS2024GCAM | Global | NGFS2024GCAM_CP | NGFS2024GCAM_DT |
| NGFS2024GCAM | Global | NGFS2024GCAM_CP | NGFS2024GCAM_NZ2050 |
| NGFS2024MESSAGE | Global | NGFS2024MESSAGE_CP | NGFS2024MESSAGE_NZ2050 |
| NGFS2024REMIND | Global | NGFS2024REMIND_CP | NGFS2024REMIND_NZ2050 |

When choosing a scenario consider: data vintage (newer is usually more
relevant), geography coverage (NGFS GCAM offers sub-global regions), the
target’s ambition level (e.g. NGFS B2DS below 2 degrees vs NZ2050 net
zero), and narrative — some NGFS scenarios such as “LD” (Low Demand)
reach net zero through demand assumptions rather than policy alone. See
<https://www.ngfs.net/en> for narrative detail.

## Minimal example

The smallest runnable stress test against the bundled data. The
parameters fall into two groups: scenario selection (which pathways to
compare and where) and financial assumptions (the DCF and PD model
knobs).

``` r

baseline_scenario <- "NGFS2024GCAM_CP"
target_scenario <- "NGFS2024GCAM_NZ2050"
scenario_geography <- "Global"
shock_year <- 2030

carbon_price_model <- "no_carbon_tax"
risk_free_rate <- 0.045
discount_rate <- 0.09
growth_rate <- 0.03
div_netprofit_prop_coef <- 1
market_passthrough_power <- 0.6
market_passthrough_primary <- 0.9
```

Parameter reference:

- `baseline_scenario`, `target_scenario`: the status-quo and shock
  scenario names.
- `scenario_geography`: region(s) to compute. Choosing a region other
  than `"Global"` filters assets to that region’s countries and uses
  region-specific pathways.
- `shock_year`: the year the transition shock is applied.
- `carbon_price_model`: which carbon tax trajectory to apply
  (`no_carbon_tax` to skip).
- `market_passthrough_power`, `market_passthrough_primary`: share of the
  carbon tax the firm passes to customers, set separately for the Power
  sector and for primary/upstream sectors (e.g. Oil&Gas, Coal).
- `risk_free_rate`, `discount_rate`, `growth_rate`,
  `div_netprofit_prop_coef`: DCF and PD valuation assumptions.

[`run_trisk_model()`](../reference/run_trisk_model.md) runs the model
and returns results at the asset grain (one row per company / asset /
country / technology):

``` r

st_results <- run_trisk_model(
  assets_data = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data = ngfs_carbon_price_testdata,
  baseline_scenario = baseline_scenario,
  target_scenario = target_scenario,
  scenario_geography = scenario_geography,
  shock_year = shock_year,
  carbon_price_model = carbon_price_model,
  risk_free_rate = risk_free_rate,
  discount_rate = discount_rate,
  growth_rate = growth_rate,
  div_netprofit_prop_coef = div_netprofit_prop_coef,
  market_passthrough_power = market_passthrough_power,
  market_passthrough_primary = market_passthrough_primary
)
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk.

npv_results <- st_results$npv_results
pd_results <- st_results$pd_results
company_trajectories <- st_results$company_trajectories
```

### Company-aggregated results

Since December 2024 TRISK runs at the company / country / technology
grain, which improves NPV and trajectory accuracy but changes the output
shape relative to older analyses.
[`run_trisk_agg()`](../reference/run_trisk_agg.md) takes the same
arguments and aggregates NPVs per company over country and technology,
restoring the pre-2024 output structure for backward compatibility or
simpler reporting. PD results are unaffected — they are already at the
company/sector grain in both functions.

``` r

st_results_agg <- run_trisk_agg(
  assets_data = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data = ngfs_carbon_price_testdata,
  baseline_scenario = baseline_scenario,
  target_scenario = target_scenario,
  scenario_geography = scenario_geography,
  shock_year = shock_year
)
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk.

npv_results_agg <- st_results_agg$npv_results
```

The aggregated NPV table drops the `country_iso2` column:

| run_id | company_id | asset_id | company_name | asset_name | sector | technology | net_present_value_baseline | net_present_value_shock | net_present_value_difference | net_present_value_change |
|:---|:---|:---|:---|:---|:---|:---|---:|---:|---:|---:|
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 101 | A101-1 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - Coal unit 1 | Coal | Coal | 97528861 | 42910542 | -54618319 | -0.5600221 |
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 101 | A101-2 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - CoalCap unit 2 | Power | CoalCap | 28130929 | 2219614 | -25911315 | -0.9210970 |
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 101 | A101-3 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - RenewablesCap unit 3 | Power | RenewablesCap | 20595776 | 33227226 | 12631449 | 0.6133029 |
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 101 | A101-4 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - GasCap unit 4 | Power | GasCap | 0 | 0 | 0 | NaN |
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 102 | A102-1 | Rhenus Energie AG | Rhenus Energie AG - CoalCap unit 1 | Power | CoalCap | 311771227 | 43509747 | -268261480 | -0.8604434 |
| 7f037076-43a1-4b87-bf00-fc576ddc805a | 102 | A102-2 | Rhenus Energie AG | Rhenus Energie AG - GasCap unit 2 | Power | GasCap | 1119222079 | 356818766 | -762403313 | -0.6811904 |

### Adding a carbon tax

To stress profits with a carbon tax, pick a `carbon_price_model` present
in your carbon data and sector-level passthrough shares
(`market_passthrough_power`, `market_passthrough_primary`) between 0
and 1. The test data ships the `GCAM 5.3+ NGFS` trajectory plus several
illustrative flat and increasing taxes:

``` r

ngfs_carbon_price_testdata %>%
  distinct(model)
#>                                  model
#> 1                       GCAM 5.3+ NGFS
#> 2                   flat_carbon_tax_50
#> 3             increasing_carbon_tax_50
#> 4 independent_increasing_carbon_tax_50
#> 5                        no_carbon_tax
```

``` r

st_results_tax <- run_trisk_model(
  assets_data = assets_testdata,
  scenarios_data = scenarios_testdata,
  financial_data = financial_features_testdata,
  carbon_data = ngfs_carbon_price_testdata,
  baseline_scenario = baseline_scenario,
  target_scenario = target_scenario,
  scenario_geography = scenario_geography,
  carbon_price_model = "GCAM 5.3+ NGFS",
  market_passthrough_power = 0.3,
  market_passthrough_primary = 0.3
)
#> -- Retyping Dataframes. 
#> -- Processing Assets and Scenarios. 
#> -- Transforming to Trisk model input. 
#> -- Calculating baseline, target, and shock trajectories. 
#> -- Applying zero-trajectory logic to production trajectories. 
#> -- Calculating net profits.
#> Joining with `by = join_by(asset_id, company_id, sector, technology)`
#> -- Calculating market risk. 
#> -- Calculating credit risk.
```

## Outputs and interpretation

Each run returns a list of three tables. For a credit analyst the
headline is the *difference* between baseline and shock columns: a large
drop from baseline to shock NPV, or a jump from baseline to shock PD,
flags a counterparty whose value or creditworthiness is sensitive to the
transition.

### NPV results

Net present value of each asset under both scenarios. Compare
`net_present_value_baseline` against `net_present_value_shock`: the gap
is the transition value-at-risk for that asset.

- `run_id`: identifier for the simulation run.
- `company_id`, `asset_id`, `company_name`, `asset_name`: identifiers.
- `country_iso2`: country of the asset (absent in
  [`run_trisk_agg()`](../reference/run_trisk_agg.md) output).
- `sector`, `technology`: classification (e.g. Oil&Gas, Coal, Power;
  Gas, CoalCap, RenewablesCap).
- `net_present_value_baseline`, `net_present_value_shock`: NPV under
  each scenario.
- `net_present_value_difference`, `net_present_value_change`: shock
  minus baseline (absolute) and the relative change.

``` r

str(npv_results)
#> tibble [29 × 12] (S3: tbl_df/tbl/data.frame)
#>  $ run_id                      : chr [1:29] "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" ...
#>  $ company_id                  : chr [1:29] "101" "101" "101" "101" ...
#>  $ asset_id                    : chr [1:29] "A101-1" "A101-2" "A101-3" "A101-4" ...
#>  $ company_name                : chr [1:29] "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" ...
#>  $ asset_name                  : chr [1:29] "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - CoalCap unit 2" "Vistula Power & Lignite SA - RenewablesCap unit 3" "Vistula Power & Lignite SA - GasCap unit 4" ...
#>  $ sector                      : chr [1:29] "Coal" "Power" "Power" "Power" ...
#>  $ technology                  : chr [1:29] "Coal" "CoalCap" "RenewablesCap" "GasCap" ...
#>  $ country_iso2                : chr [1:29] "Global" "Global" "Global" "Global" ...
#>  $ net_present_value_baseline  : num [1:29] 9.75e+07 2.81e+07 2.06e+07 0.00 3.12e+08 ...
#>  $ net_present_value_shock     : num [1:29] 42910542 2219614 33227226 0 43509747 ...
#>  $ net_present_value_difference: num [1:29] -5.46e+07 -2.59e+07 1.26e+07 0.00 -2.68e+08 ...
#>  $ net_present_value_change    : num [1:29] -0.56 -0.921 0.613 NaN -0.86 ...
```

| run_id | company_id | asset_id | company_name | asset_name | sector | technology | country_iso2 | net_present_value_baseline | net_present_value_shock | net_present_value_difference | net_present_value_change |
|:---|:---|:---|:---|:---|:---|:---|:---|---:|---:|---:|---:|
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | A101-1 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - Coal unit 1 | Coal | Coal | Global | 97528861 | 42910542 | -54618319 | -0.5600221 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | A101-2 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - CoalCap unit 2 | Power | CoalCap | Global | 28130929 | 2219614 | -25911315 | -0.9210970 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | A101-3 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - RenewablesCap unit 3 | Power | RenewablesCap | Global | 20595776 | 33227226 | 12631449 | 0.6133029 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | A101-4 | Vistula Power & Lignite SA | Vistula Power & Lignite SA - GasCap unit 4 | Power | GasCap | Global | 0 | 0 | 0 | NaN |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 102 | A102-1 | Rhenus Energie AG | Rhenus Energie AG - CoalCap unit 1 | Power | CoalCap | Global | 311771227 | 43509747 | -268261480 | -0.8604434 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 102 | A102-2 | Rhenus Energie AG | Rhenus Energie AG - GasCap unit 2 | Power | GasCap | Global | 1119222079 | 356818766 | -762403313 | -0.6811904 |

### PD results

Probability of default per company and term, before and after the shock.
The `pd_shock - pd_baseline` spread is the transition-driven increase in
default risk to feed into credit models.

- `run_id`, `company_id`, `company_name`: identifiers.
- `sector`: company sector.
- `term`: horizon of the PD estimate.
- `pd_baseline`, `pd_shock`: PD under each scenario.

``` r

str(pd_results)
#> tibble [364 × 7] (S3: tbl_df/tbl/data.frame)
#>  $ run_id      : chr [1:364] "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" ...
#>  $ company_id  : chr [1:364] "101" "101" "101" "101" ...
#>  $ company_name: chr [1:364] "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" ...
#>  $ sector      : chr [1:364] "Coal" "Coal" "Coal" "Coal" ...
#>  $ term        : int [1:364] 1 2 3 4 5 6 7 8 9 10 ...
#>  $ pd_baseline : num [1:364] 0.00288 0.02765 0.06234 0.09608 0.12637 ...
#>  $ pd_shock    : num [1:364] 0.0161 0.0696 0.1194 0.1599 0.193 ...
```

| run_id | company_id | company_name | sector | term | pd_baseline | pd_shock |
|:---|:---|:---|:---|---:|---:|---:|
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 1 | 0.0028773 | 0.0160827 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 2 | 0.0276454 | 0.0695952 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 3 | 0.0623374 | 0.1193973 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 4 | 0.0960763 | 0.1599445 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 5 | 0.1263655 | 0.1930066 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | 101 | Vistula Power & Lignite SA | Coal | 6 | 0.1530899 | 0.2204948 |

### Company trajectories

The year-by-year detail behind the NPV and PD numbers: production,
prices and profits along each pathway. Use this to audit *why* a
company’s value moved — for example a coal asset whose shock-scenario
production collapses while its baseline holds.

- `run_id`, `asset_id`, `asset_name`, `company_id`, `company_name`,
  `country_iso2`: identifiers.
- `year`, `sector`, `technology`: time and classification.
- `production_plan_company_technology`: the company’s own production
  plan.
- `production_baseline_scenario`, `production_target_scenario`,
  `production_shock_scenario`: production along each pathway.
- `pd`, `net_profit_margin`, `debt_equity_ratio`, `volatility`:
  carried-through financial features.
- `scenario_price_baseline`, `price_shock_scenario`: prices per
  scenario.
- `net_profits_baseline_scenario`, `net_profits_shock_scenario`: net
  profits per scenario.
- `discounted_net_profits_baseline_scenario`,
  `discounted_net_profits_shock_scenario`: discounted net profits
  feeding the NPV.

``` r

str(company_trajectories)
#> tibble [841 × 23] (S3: tbl_df/tbl/data.frame)
#>  $ run_id                                  : chr [1:841] "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" "40d20909-b842-49d6-aa89-4649bf9f4cb7" ...
#>  $ asset_id                                : chr [1:841] "A101-1" "A101-1" "A101-1" "A101-1" ...
#>  $ asset_name                              : chr [1:841] "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" "Vistula Power & Lignite SA - Coal unit 1" ...
#>  $ company_id                              : chr [1:841] "101" "101" "101" "101" ...
#>  $ company_name                            : chr [1:841] "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" "Vistula Power & Lignite SA" ...
#>  $ country_iso2                            : chr [1:841] "Global" "Global" "Global" "Global" ...
#>  $ sector                                  : chr [1:841] "Coal" "Coal" "Coal" "Coal" ...
#>  $ technology                              : chr [1:841] "Coal" "Coal" "Coal" "Coal" ...
#>  $ year                                    : num [1:841] 2023 2024 2025 2026 2027 ...
#>  $ production_plan_company_technology      : num [1:841] 5146700 5022580 5195920 5023650 4551780 ...
#>  $ production_baseline_scenario            : num [1:841] 5146700 5022580 5195920 5023650 4551780 ...
#>  $ production_target_scenario              : num [1:841] 5146700 5072450 4998201 4622024 4245847 ...
#>  $ production_shock_scenario               : num [1:841] 5146700 5022580 5195920 5023650 4551780 ...
#>  $ pd                                      : num [1:841] 0.00482 0.00482 0.00482 0.00482 0.00482 ...
#>  $ net_profit_margin                       : num [1:841] 0.0484 0.0484 0.0484 0.0484 0.0484 ...
#>  $ debt_equity_ratio                       : num [1:841] 0.583 0.583 0.583 0.583 0.583 ...
#>  $ volatility                              : num [1:841] 0.355 0.355 0.355 0.355 0.355 ...
#>  $ scenario_price_baseline                 : num [1:841] 59.5 59.3 59.2 59.4 59.5 ...
#>  $ price_shock_scenario                    : num [1:841] 59.5 59.3 59.2 59.4 59.5 ...
#>  $ net_profits_baseline_scenario           : num [1:841] 14811327 14423132 14888837 14437675 13120034 ...
#>  $ net_profits_shock_scenario              : num [1:841] 14811327 14423132 14888837 14437675 13120034 ...
#>  $ discounted_net_profits_baseline_scenario: num [1:841] 14811327 13232231 12531636 11148534 9294563 ...
#>  $ discounted_net_profits_shock_scenario   : num [1:841] 14811327 13232231 12531636 11148534 9294563 ...
```

| run_id | asset_id | asset_name | company_id | company_name | country_iso2 | sector | technology | year | production_plan_company_technology | production_baseline_scenario | production_target_scenario | production_shock_scenario | pd | net_profit_margin | debt_equity_ratio | volatility | scenario_price_baseline | price_shock_scenario | net_profits_baseline_scenario | net_profits_shock_scenario | discounted_net_profits_baseline_scenario | discounted_net_profits_shock_scenario |
|:---|:---|:---|:---|:---|:---|:---|:---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2023 | 5146700 | 5146700 | 5146700 | 5146700 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.45475 | 59.45475 | 14811327 | 14811327 | 14811327 | 14811327 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2024 | 5022580 | 5022580 | 5072450 | 5022580 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.32724 | 59.32724 | 14423132 | 14423132 | 13232231 | 13232231 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2025 | 5195920 | 5195920 | 4998201 | 5195920 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.19973 | 59.19973 | 14888837 | 14888837 | 12531636 | 12531636 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2026 | 5023650 | 5023650 | 4622024 | 5023650 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.37441 | 59.37441 | 14437675 | 14437675 | 11148534 | 11148534 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2027 | 4551780 | 4551780 | 4245847 | 4551780 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.54909 | 59.54909 | 13120034 | 13120034 | 9294563 | 9294563 |
| 40d20909-b842-49d6-aa89-4649bf9f4cb7 | A101-1 | Vistula Power & Lignite SA - Coal unit 1 | 101 | Vistula Power & Lignite SA | Global | Coal | Coal | 2028 | NA | 4516026 | 3869670 | 4516026 | 0.004821 | 0.0484037 | 0.582671 | 0.3552948 | 59.72377 | 59.72377 | 13055161 | 13055161 | 8484959 | 8484959 |

## Caveats

- **Scenario coverage is uneven.** Some sectors (notably steel) have far
  fewer scenarios than power, because of upstream data limitations.
  Always pair a baseline and target from the same provider and vintage.
- **Geography filtering is implicit.** Choosing a `scenario_geography`
  other than `"Global"` silently drops assets outside that region’s
  countries — check your asset count after filtering.
- **Carbon tax requires matching data.** A `carbon_price_model` only
  takes effect if that model exists in `carbon_data`; otherwise leave it
  as `no_carbon_tax`.
- **Bundled data is mock data.** The bundled book is fictional (invented
  companies and exposures on real scenario pathways); it exists to make
  the examples runnable and realistic in shape, not to produce
  representative risk numbers — use the downloaded production inputs for
  real analysis.

## See also

- `getting-started` — install and run your first stress test.
- `simple-portfolio-analysis` — apply TRISK to a portfolio of
  counterparties.
- `pd-el-integration` — turn shocked PDs into expected-loss figures.
- `sensitivity-analysis` — sweep parameters to test result stability.
