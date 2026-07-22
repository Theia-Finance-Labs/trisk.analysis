# Tests for the `view` argument on pipeline_trisk_pd_integration_bars():
# a "delta" view (signed TRISK adjustment in bps) alongside the default
# "levels" view (the four-bar PD-level plot). Mirrors the sign conventions and
# introspection idioms used in test-plots.R for the EL adjustment plot.

# Helper: pull the y-axis transform name off an (unbuilt) ggplot. In ggplot2
# 3.5.x the transform object lives on `$trans` (class "transform"); "identity"
# means a plain linear axis, "pseudo_log" the compressed axis.
y_trans_name <- function(p) {
  p$scales$get_scales("y")$trans$name
}

test_that("view = 'delta' returns a ggplot with a signed bps delta column", {
  df <- make_test_analysis_data()
  integrated <- integrate_pd(df, method = "absolute")
  p <- pipeline_trisk_pd_integration_bars(integrated, view = "delta")

  expect_s3_class(p, "ggplot")
  expect_true("delta_bps" %in% colnames(p$data))

  # delta_bps = (EAD-weighted adjusted - EAD-weighted internal) * 1e4.
  # Coal (company A only): internal 0.00, adjusted 0.05 -> +500 bps.
  # Power (B: exp 200 / C: exp 300): internal 0.014, adjusted 0.033 -> +190 bps.
  expect_equal(p$data$delta_bps[p$data$sector == "Coal"], 500, tolerance = 1e-6)
  expect_equal(p$data$delta_bps[p$data$sector == "Power"], 190, tolerance = 1e-6)
})

test_that("view = 'levels' (default) still returns the four-bar PD-level plot", {
  df <- make_test_analysis_data()
  integrated <- integrate_pd(df, method = "absolute")

  # Default call is unchanged (backward compatible).
  p_default <- pipeline_trisk_pd_integration_bars(integrated)
  expect_s3_class(p_default, "ggplot")
  expect_true("pd_type" %in% colnames(p_default$data))
  expect_setequal(
    as.character(unique(p_default$data$pd_type)),
    c("internal", "baseline", "shock", "trisk_adjusted")
  )

  # Explicit view = "levels" is identical in structure.
  p_levels <- pipeline_trisk_pd_integration_bars(integrated, view = "levels")
  expect_s3_class(p_levels, "ggplot")
  expect_true("pd_type" %in% colnames(p_levels$data))
})

test_that("delta view uses a linear y scale; levels view keeps pseudo_log", {
  df <- make_test_analysis_data()
  integrated <- integrate_pd(df, method = "absolute")

  p_delta <- pipeline_trisk_pd_integration_bars(integrated, view = "delta")
  expect_identical(y_trans_name(p_delta), "identity")
  expect_false(identical(y_trans_name(p_delta), "pseudo_log"))

  # The default levels view still spreads PD levels on the pseudo-log axis.
  p_levels <- pipeline_trisk_pd_integration_bars(integrated)
  expect_identical(y_trans_name(p_levels), "pseudo_log")
})

test_that("delta view classifies sign as worse / better / neutral", {
  # Controlled portfolio_long so we can drive one sector positive (worse), one
  # negative (better), and one exactly zero (neutral). Mirrors the EL
  # adjustment near-zero test in test-plots.R.
  portfolio_long <- tibble::tibble(
    sector             = rep(c("WorseSec", "BetterSec", "NeutralSec"), each = 2),
    pd_type            = rep(c("internal", "trisk_adjusted"), times = 3),
    pd_value           = c(0.02, 0.03,   # WorseSec:  +0.01 -> +100 bps
                           0.02, 0.01,   # BetterSec: -0.01 -> -100 bps
                           0.02, 0.02),  # NeutralSec: 0.00  ->    0 bps
    exposure_value_usd = 100
  )
  integration_result <- list(portfolio_long = portfolio_long)

  prepared <- trisk.analysis:::prepare_for_pd_delta_plot(
    integration_result, facet_var = "sector"
  )

  expect_equal(prepared$delta_bps[prepared$sector == "WorseSec"], 100, tolerance = 1e-6)
  expect_equal(prepared$delta_bps[prepared$sector == "BetterSec"], -100, tolerance = 1e-6)
  expect_equal(prepared$delta_bps[prepared$sector == "NeutralSec"], 0, tolerance = 1e-6)

  expect_equal(prepared$sign[prepared$sector == "WorseSec"], "worse")
  expect_equal(prepared$sign[prepared$sector == "BetterSec"], "better")
  expect_equal(prepared$sign[prepared$sector == "NeutralSec"], "neutral")
})

test_that("delta view maps worse -> red and better -> green in the fill scale", {
  portfolio_long <- tibble::tibble(
    sector             = rep(c("WorseSec", "BetterSec"), each = 2),
    pd_type            = rep(c("internal", "trisk_adjusted"), times = 2),
    pd_value           = c(0.02, 0.03, 0.02, 0.01),
    exposure_value_usd = 100
  )
  integration_result <- list(portfolio_long = portfolio_long)

  p <- pipeline_trisk_pd_integration_bars(integration_result, view = "delta")
  fill_scale <- ggplot2::ggplot_build(p)$plot$scales$get_scales("fill")
  expect_equal(unname(fill_scale$palette(2)["worse"]), TRISK_HEX_RED)
  expect_equal(unname(fill_scale$palette(2)["better"]), STATUS_GREEN)
})
