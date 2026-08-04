#' Financial Risk Visualization via Expected Loss Plot
#'
#' Generates a plot that visualizes expected loss (EL = EAD * LGD * PD) per
#' segment as side-by-side baseline-versus-shock bars. Because EL is a strictly
#' positive level (not a signed change), it is drawn as grouped columns rather
#' than reusing the exposure-change carve-out geometry, so the shock's effect on
#' loss reads directly from the height difference between the two bars.
#'
#' @param analysis_data Dataframe with financial exposure and expected loss data, segmented by various categories.
#' @param facet_var Categorical variable for segmenting the data on the x-axis, enabling detailed risk analysis across segments.
#' @param granularity Character vector specifying the grouping columns for aggregation.
#'
#' @return A ggplot object displaying expected loss segmented by `facet_var`, crucial for risk management decisions.
#' @export
pipeline_trisk_expected_loss_plot <- function(
    analysis_data,
    facet_var = "sector",
    granularity = c("sector")) {
  analysis_data <- analysis_data |>
    aggregate_facts(group_cols = granularity) |>
    compute_analysis_metrics()

  data_expected_loss_plot <- prepare_for_expected_loss_plot(
    analysis_data = analysis_data,
    facet_var = facet_var
  )

  expected_loss_plot <- draw_expected_loss_plot(
    data_expected_loss_plot = data_expected_loss_plot,
    x_var = facet_var
  )
  return(expected_loss_plot)
}

#' Data Preparation for Financial Risk Visualization
#'
#' Prepares dataset for plotting by transforming financial risk data, including expected losses and exposure values, into a format that allows for aggregated analysis across specified segments. Essential for highlighting financial vulnerabilities and focusing risk management efforts.
#'
#' @param analysis_data Dataset including detailed financial risk metrics, to be transformed for visualization.
#' @param facet_var Segmentation variable used to categorize and analyze financial risk across different divisions.
#'
#' @return Dataframe optimized for visualizing financial risk, with aggregated metrics for each segment.
#' @keywords internal
prepare_for_expected_loss_plot <- function(analysis_data, facet_var) {
  data_expected_loss_plot <- analysis_data |>
    tidyr::pivot_longer(
      cols = tidyr::starts_with("expected_loss_"),
      names_to = "el_type",
      values_to = "el_value",
      names_prefix = "expected_loss_"
    ) |>
    dplyr::filter(!.data$el_type %in% c("difference", "portfolio")) |>
    dplyr::group_by(dplyr::across(dplyr::all_of(c(facet_var, "el_type")))) |>
    dplyr::summarise(
      el_value = sum(.data$el_value, na.rm = T),
      exposure_value_usd = sum(.data$exposure_value_usd, na.rm = T)
    ) |>
    dplyr::select_at(c(facet_var, "exposure_value_usd", "el_type", "el_value"))
  return(data_expected_loss_plot)
}

#' Generate Expected Loss Baseline-vs-Shock Plot
#'
#' Draws expected loss as grouped (dodged) columns per segment, one column for
#' the baseline scenario and one for the shock scenario. Uses the trajectory
#' palette (mint baseline, orange shock) so the plot is visually consistent with
#' the other baseline/shock comparisons in the package. Kept separate from
#' [draw_exposure_change_plot()] because EL is a positive level, not a signed
#' change, so it must not be carved out of an exposure reference bar.
#'
#' @param data_expected_loss_plot Prepared dataframe with columns `el_type`
#'   (values `baseline` / `shock`), `el_value`, and the `x_var` grouping column.
#' @param x_var Grouping variable for the x-axis (typically `sector`).
#'
#' @return A ggplot object showing baseline-vs-shock expected loss per segment.
#' @keywords internal
draw_expected_loss_plot <- function(data_expected_loss_plot, x_var) {
  fill_palette <- c(
    baseline = "#00c082",
    shock    = "#ff9623"
  )

  expected_loss_plot <- ggplot2::ggplot(
    data_expected_loss_plot,
    ggplot2::aes(
      x = !!rlang::sym(x_var),
      y = .data$el_value,
      fill = .data$el_type
    )
  ) +
    ggplot2::geom_col(position = ggplot2::position_dodge()) +
    ggplot2::scale_fill_manual(
      name = "Scenario",
      values = fill_palette,
      breaks = c("baseline", "shock"),
      labels = c(baseline = "Baseline", shock = "Shock")
    ) +
    ggplot2::scale_y_continuous(labels = scales::unit_format(unit = "M", scale = 1e-6)) +
    ggplot2::labs(
      x = "",
      y = "Expected loss (USD)",
      title = "Expected loss: baseline vs shock",
      subtitle = "EL = EAD \u00d7 LGD \u00d7 PD, aggregated per sector"
    ) +
    TRISK_PLOT_THEME_FUNC() +
    ggplot2::theme(
      axis.text.x = ggplot2::element_text(angle = 45, hjust = 1)
    )

  return(expected_loss_plot)
}
