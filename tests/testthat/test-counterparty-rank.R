# Counterparty EL adjustment ranking table — obligor-level aggregation,
# ranking under both metrics, exposure-column preference, and the exported
# attr(., "data") contract. Numeric fingerprints on a synthetic 4-obligor frame:
#   A: 2 positions (Power + Coal -> "Multiple"), adj +30 +20 = +50,
#      exposure 1000+1000 = 2000  -> bps = 50/2000*1e4 = 250
#   B: 1 position, adj +80, exposure 500   -> bps = 1600
#   C: 1 position, adj -60, exposure 10000 -> bps = -60   (negative mover)
#   D: 1 position, adj +10, exposure 4000  -> bps = 25
# abs_adjustment order: B(80) > C(60) > A(50) > D(10) — the NEGATIVE C must
# outrank the smaller positive A and D. adjustment_bps order:
# B(1600) > A(250) > C(60) > D(25) — a different permutation, so the two modes
# are distinguishable.
make_rank_test_portfolio <- function() {
  tibble::tibble(
    company_id          = c("A", "A", "B", "C", "D"),
    company_name        = c("Alpha", "Alpha", "Beta", "Gamma", "Delta"),
    sector              = c("Power", "Coal", "Power", "Power", "Power"),
    technology          = c("RenewablesCap", "Coal", "CoalCap", "GasCap", "OilCap"),
    term                = c(1L, 1L, 1L, 1L, 1L),
    # exposure_at_default deliberately differs from exposure_value_usd so the
    # preference test can tell which one was summed.
    exposure_at_default = c(1000, 1000, 500, 10000, 4000),
    exposure_value_usd  = c(999, 999, 499, 9999, 3999),
    internal_el         = c(10, 10, 20, 100, 5),
    trisk_adjusted_el   = c(40, 30, 100, 40, 15),
    el_adjustment       = c(30, 20, 80, -60, 10)
  )
}

test_that("abs_adjustment mode ranks by |el_adjustment|, negative movers included", {
  tbl <- pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(),
                                                rank_by = "abs_adjustment")
  expect_s3_class(tbl, "knitr_kable")

  data <- attr(tbl, "data")
  # C's -60 must outrank A's +50 and D's +10 despite being a loss improvement.
  expect_equal(data$company_id, c("B", "C", "A", "D"))
  expect_equal(data$rank, 1:4)
  # Obligor-level numeric fingerprints.
  expect_equal(data$el_adjustment, c(80, -60, 50, 10))
  expect_equal(data$internal_el, c(20, 100, 20, 5))
  expect_equal(data$trisk_adjusted_el, c(100, 40, 70, 15))
  expect_equal(data$n_positions, c(1L, 1L, 2L, 1L))
})

test_that("adjustment_bps mode ranks by |bps| — a different permutation", {
  tbl <- pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(),
                                                rank_by = "adjustment_bps")
  data <- attr(tbl, "data")
  expect_equal(data$company_id, c("B", "A", "C", "D"))
  # Signed bps fingerprints: el_adjustment / exposure * 1e4.
  expect_equal(data$adjustment_bps, c(1600, 250, -60, 25))
})

test_that("rank_by is match.arg'd", {
  expect_error(
    pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(),
                                           rank_by = "banana"),
    "arg"
  )
})

test_that("top_n truncates the table but attr data keeps all obligors", {
  tbl <- pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(),
                                                top_n = 2)
  html <- as.character(tbl)
  # Top-2 under abs ordering are B and C; A and D must not be rendered.
  expect_true(grepl("Beta", html, fixed = TRUE))
  expect_true(grepl("Gamma", html, fixed = TRUE))
  expect_false(grepl("Alpha", html, fixed = TRUE))
  expect_false(grepl("Delta", html, fixed = TRUE))
  # Export contract: ALL obligors survive in the attached data.
  expect_equal(nrow(attr(tbl, "data")), 4L)
})

test_that("top_n larger than the number of obligors returns all rows", {
  tbl <- pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(),
                                                top_n = 99)
  html <- as.character(tbl)
  for (nm in c("Alpha", "Beta", "Gamma", "Delta")) {
    expect_true(grepl(nm, html, fixed = TRUE))
  }
})

test_that("multi-sector obligor is labelled 'Multiple', single-sector keeps its label", {
  data <- attr(pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio()),
               "data")
  expect_equal(data$sector[data$company_id == "A"], "Multiple")
  expect_equal(data$sector[data$company_id == "B"], "Power")
})

test_that("exposure_at_default is preferred over exposure_value_usd", {
  data <- attr(pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio()),
               "data")
  # A: 1000 + 1000 = 2000 from exposure_at_default (would be 1998 from
  # exposure_value_usd).
  expect_equal(data$exposure[data$company_id == "A"], 2000)
  expect_equal(data$exposure[data$company_id == "C"], 10000)

  # Fallback: with exposure_at_default absent, exposure_value_usd is summed.
  no_ead <- make_rank_test_portfolio() |>
    dplyr::select(-"exposure_at_default")
  data_fb <- attr(pipeline_trisk_counterparty_rank_table(no_ead), "data")
  expect_equal(data_fb$exposure[data_fb$company_id == "A"], 1998)
})

test_that("zero-exposure obligor gets NA bps without error and ranks last on bps", {
  df <- make_rank_test_portfolio()
  zero_row <- tibble::tibble(
    company_id = "Z", company_name = "Zero", sector = "Power",
    technology = "GasCap", term = 1L,
    exposure_at_default = 0, exposure_value_usd = 0,
    internal_el = 1, trisk_adjusted_el = 3, el_adjustment = 2
  )
  data <- attr(
    pipeline_trisk_counterparty_rank_table(dplyr::bind_rows(df, zero_row),
                                           rank_by = "adjustment_bps"),
    "data"
  )
  expect_true(is.na(data$adjustment_bps[data$company_id == "Z"]))
  # NA bps sorts last under adjustment_bps ranking.
  expect_equal(data$company_id[nrow(data)], "Z")
})

test_that("company_name is optional — table renders with id only", {
  no_name <- make_rank_test_portfolio() |>
    dplyr::select(-"company_name")
  tbl <- pipeline_trisk_counterparty_rank_table(no_name)
  expect_s3_class(tbl, "knitr_kable")
  # kable pads cells: the Company cell is the bare id.
  expect_true(grepl("> B </td>", as.character(tbl), fixed = TRUE))
  expect_false("company_name" %in% colnames(attr(tbl, "data")))
})

test_that("missing required columns raise an informative error naming them", {
  broken <- make_rank_test_portfolio() |>
    dplyr::select(-"el_adjustment")
  expect_error(
    pipeline_trisk_counterparty_rank_table(broken),
    "missing required columns.*el_adjustment"
  )
  # Missing BOTH exposure columns errors loudly too (resolve_notional_exposure).
  no_exposure <- make_rank_test_portfolio() |>
    dplyr::select(-"exposure_at_default", -"exposure_value_usd")
  expect_error(
    pipeline_trisk_counterparty_rank_table(no_exposure),
    "exposure_at_default.*exposure_value_usd"
  )
})

test_that("zero-row input and invalid top_n raise informative errors", {
  expect_error(
    pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio()[0, ]),
    "zero rows"
  )
  expect_error(
    pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(), top_n = 0),
    "top_n"
  )
  expect_error(
    pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio(), top_n = "ten"),
    "top_n"
  )
})

test_that("EL Adjustment cell is coloured and bold; direction arrows are signed", {
  tbl <- pipeline_trisk_counterparty_rank_table(make_rank_test_portfolio())
  html <- as.character(tbl)
  # Positive adjustment (B, +80) renders red; negative (C, -60) renders green.
  # kableExtra::cell_spec converts hex to rgba: #F53D3F -> rgba(245, 61, 63, ...)
  # and #3D8B5E -> rgba(61, 139, 94, ...).
  expect_true(grepl("rgba(245, 61, 63", html, fixed = TRUE))   # TRISK_HEX_RED
  expect_true(grepl("rgba(61, 139, 94", html, fixed = TRUE))   # STATUS_GREEN
  expect_true(grepl("font-weight: bold", html, fixed = TRUE))
  # Direction column: up for worse loss, down for better. Assert on the attached
  # data (the HTML rendering of the arrow glyphs is locale-dependent under
  # non-UTF-8 Rscript sessions).
  data <- attr(tbl, "data")
  expect_equal(data$direction[data$company_id == "C"], "\u2193")
  expect_equal(data$direction[data$company_id == "B"], "\u2191")
})
