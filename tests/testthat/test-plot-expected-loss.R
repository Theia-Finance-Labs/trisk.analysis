# Tests for pipeline_trisk_expected_loss_plot (EL plot fix).
#
# The EL plot previously reused draw_exposure_change_plot() with a strictly
# positive el_value. That rendered expected losses as green "Gain" tiles stacked
# ABOVE the grey exposure bar and inherited the exposure-plot title, so losses
# read as "exposure increases under shock". These tests pin the corrected
# design: a dodged baseline-vs-shock bar chart, no tile layer, and its own title
# distinct from the exposure-change plot.

# compute_analysis_metrics() needs net_present_value_baseline/shock; the base
# fixture omits them (it carries only EL/PD inputs), so augment it here -- same
# idiom as test-tech-mix.R and test-exposure-fanout.R.
make_el_analysis_data <- function() {
  make_test_analysis_data() |>
    dplyr::mutate(
      net_present_value_baseline = c(1000, 2000, 3000),
      net_present_value_shock    = c(700, 1500, 2800)
    )
}

# First class of each layer's geom, e.g. "GeomCol", "GeomTile".
el_geom_classes <- function(p) {
  vapply(p$layers, function(layer) class(layer$geom)[[1]], character(1))
}

test_that("expected_loss plot contains no GeomTile layer", {
  p <- pipeline_trisk_expected_loss_plot(make_el_analysis_data())

  expect_s3_class(p, "ggplot")
  expect_false("GeomTile" %in% el_geom_classes(p))
})

test_that("expected_loss plot is a dodged bar chart filled by el_type", {
  p <- pipeline_trisk_expected_loss_plot(make_el_analysis_data())

  col_idx <- which(el_geom_classes(p) %in% c("GeomCol", "GeomBar"))
  expect_gte(length(col_idx), 1L)

  positions <- vapply(
    p$layers[col_idx],
    function(layer) class(layer$position)[[1]],
    character(1)
  )
  expect_true(any(grepl("Dodge", positions)))

  fill_mapping <- p$mapping$fill
  if (is.null(fill_mapping)) {
    fill_mapping <- p$layers[[col_idx[[1]]]]$mapping$fill
  }
  expect_false(is.null(fill_mapping))
  expect_match(rlang::as_label(fill_mapping), "el_type")
})

test_that("expected_loss plot title differs from exposure_change plot title", {
  el_plot <- pipeline_trisk_expected_loss_plot(make_el_analysis_data())
  exposure_plot <- pipeline_trisk_exposure_change_plot(make_el_analysis_data())

  expect_false(identical(el_plot$labels$title, exposure_plot$labels$title))
})
