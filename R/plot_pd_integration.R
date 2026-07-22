#' PD integration bar plot (4-bar grouped)
#'
#' Draws four bars per facet group: Internal PD (navy), TRISK Baseline (mint),
#' TRISK Shock (orange), TRISK-Adjusted PD (purple). The four-colour palette
#' matches `plot_multi_trajectories()` for visual consistency across vignettes.
#'
#' At `granularity = "sector"` (default), the term dimension is collapsed and
#' bars are EAD-weighted means of PD per sector x pd_type. Each sector gets a
#' row of four bars (one per pd_type). At `granularity = "firm"`, one group of
#' four bars per firm/technology row; sectors are the facet. When the input
#' has multiple terms per firm, only the shortest term is kept (exact
#' loan-level exposure PDs are not used downstream). Firm view reveals
#' within-sector heterogeneity that sector aggregation hides.
#'
#' The `scale` argument controls y-axis transformation. `"pseudo_log"` (the
#' default, via [scales::pseudo_log_trans()]) is zero-safe and spreads values
#' that span many orders of magnitude, useful when baseline PDs underflow.
#' Pass `scale = "linear"` for a plain percent axis if all values sit in a
#' comparable range.
#'
#' The `view` argument switches what the plot shows. `"levels"` (the default)
#' draws the four PD-level bars described above. `"delta"` instead draws a
#' single signed bar per facet group: the EAD-weighted TRISK adjustment
#' (adjusted minus internal) in basis points, on a linear axis. Because the
#' adjustment is only a few bps on a ~2% PD level, it is invisible in the
#' levels view (all four bars look identical); the delta view is the one to
#' read when judging materiality. Bars are coloured by sign, mirroring
#' [pipeline_trisk_el_adjustment_bars()]: red when TRISK worsens risk
#' (positive delta), green when it improves risk (negative delta), grey when
#' the adjustment is negligible. `granularity` and `scale` are ignored in the
#' delta view (it always aggregates to `facet_var` groups on a linear axis).
#'
#' @param integration_result Output of [integrate_pd()] (a list with
#'   `$portfolio_long`, which must include `exposure_value_usd`).
#' @param facet_var Column used for facets. Default `"sector"`.
#' @param granularity One of `"sector"` (EAD-weighted mean per pd_type) or
#'   `"firm"` (one bar group per firm/technology/term). Default `"sector"`.
#'   Ignored when `view = "delta"`.
#' @param view One of `"levels"` (default; four PD-level bars per group) or
#'   `"delta"` (one signed adjustment bar per group, in bps, linear axis).
#' @param scale One of `"pseudo_log"` (default) or `"linear"`. Applies to the
#'   levels view only; the delta view is always linear.
#' @return A ggplot2 object.
#' @export
pipeline_trisk_pd_integration_bars <- function(integration_result,
                                                facet_var = "sector",
                                                granularity = c("sector", "firm"),
                                                view = c("levels", "delta"),
                                                scale = c("pseudo_log", "linear")) {
  granularity <- match.arg(granularity)
  view <- match.arg(view)
  scale <- match.arg(scale)
  if (view == "delta") {
    delta_data <- prepare_for_pd_delta_plot(integration_result, facet_var)
    return(draw_pd_delta_plot(delta_data, facet_var))
  }
  plot_data <- prepare_for_pd_integration_plot(integration_result, facet_var, granularity)
  return(draw_pd_integration_plot(plot_data, facet_var, granularity, scale))
}

prepare_for_pd_integration_plot <- function(integration_result, facet_var,
                                            granularity = "sector") {
  long <- integration_result$portfolio_long
  if (granularity == "sector") {
    # EAD-weighted mean per (sector, pd_type), aggregating across all loans
    # and across all term values for that sector. The term dimension is
    # collapsed at this granularity.
    long |>
      dplyr::group_by(dplyr::across(dplyr::all_of(c(facet_var, "pd_type")))) |>
      dplyr::summarise(
        pd_value = stats::weighted.mean(.data$pd_value,
                                        .data$exposure_value_usd, na.rm = TRUE),
        .groups = "drop"
      )
  } else {
    # Firm view: keep only the shortest term per firm. Exact loan-level
    # exposure PDs are not used downstream, so a single representative
    # term per firm is sufficient and avoids two near-duplicate rows
    # per company in the plot.
    long |>
      dplyr::group_by(.data$company_id, .data$technology) |>
      dplyr::filter(.data$term == min(.data$term, na.rm = TRUE)) |>
      dplyr::ungroup() |>
      dplyr::mutate(firm_label = paste(.data$company_id, .data$technology,
                                       sep = "/")) |>
      dplyr::select(dplyr::any_of(c(facet_var)), "firm_label", "term",
                    "pd_type", "pd_value")
  }
}

# Delta view data prep: reuse the sector aggregation from the levels view
# (EAD-weighted mean per pd_type), then pivot the internal and adjusted rows
# side by side and compute the signed adjustment in bps. Keeping the same
# aggregation as the levels view guarantees the two views reconcile: the delta
# bar is exactly the gap between the internal and adjusted level bars.
prepare_for_pd_delta_plot <- function(integration_result, facet_var) {
  levels_data <- prepare_for_pd_integration_plot(integration_result, facet_var,
                                                 granularity = "sector")
  delta_data <- levels_data |>
    dplyr::filter(.data$pd_type %in% c("internal", "trisk_adjusted")) |>
    dplyr::mutate(pd_type = as.character(.data$pd_type)) |>
    tidyr::pivot_wider(names_from = "pd_type", values_from = "pd_value") |>
    dplyr::mutate(
      delta_bps = (.data$trisk_adjusted - .data$internal) * BPS_PER_UNIT,
      sign = dplyr::case_when(
        abs(.data$delta_bps) < 1e-6 ~ "neutral",
        .data$delta_bps > 0         ~ "worse",
        TRUE                        ~ "better"
      )
    )
  return(delta_data)
}

# Delta view renderer: one horizontal signed bar per facet group, coloured by
# sign. Mirrors draw_el_adjustment_plot()'s conventions (coord_flip, reorder,
# sign palette, guide = "none") so the PD and EL adjustment plots read the same
# way. The axis is linear (bps), with pretty breaks.
draw_pd_delta_plot <- function(plot_data, facet_var) {
  facet_sym <- rlang::sym(facet_var)

  p <- ggplot2::ggplot(
    plot_data,
    ggplot2::aes(x = stats::reorder(!!facet_sym, .data$delta_bps),
                 y = .data$delta_bps,
                 fill = .data$sign)
  ) +
    ggplot2::geom_col() +
    ggplot2::coord_flip() +
    ggplot2::scale_fill_manual(values = c(worse   = TRISK_HEX_RED,
                                          better  = STATUS_GREEN,
                                          neutral = TRISK_HEX_GREY),
                               guide = "none") +
    ggplot2::scale_y_continuous(breaks = scales::breaks_pretty()) +
    TRISK_PLOT_THEME_FUNC() +
    ggplot2::labs(x = "", y = "PD adjustment (bps, adjusted - internal)",
                  title = "PD integration: TRISK adjustment by sector")
  return(p)
}

draw_pd_integration_plot <- function(plot_data, facet_var,
                                     granularity = "sector",
                                     scale = "pseudo_log") {
  # Trajectory-aligned palette: navy, mint, orange, purple. Each colour has
  # a distinct semantic role so the four bar types remain visually separable
  # without relying on order-of-presentation cues.
  fill_palette <- c(
    internal       = "#1b324f",
    baseline       = "#00c082",
    shock          = "#ff9623",
    trisk_adjusted = "#574099"
  )

  y_scale <- if (scale == "pseudo_log") {
    # check.overlap drops labels that would collide: the compressed pseudo-log
    # breaks (0, 1bp, 10bp, 1%, 5%, 15%) bunch near zero and render on top of
    # each other otherwise.
    ggplot2::scale_y_continuous(
      transform = scales::pseudo_log_trans(sigma = PSEUDO_LOG_SIGMA_DEFAULT),
      breaks    = c(0, 1e-4, 1e-3, 0.01, 0.05, 0.15),
      labels    = scales::percent_format(accuracy = 0.01),
      guide     = ggplot2::guide_axis(check.overlap = TRUE)
    )
  } else {
    ggplot2::scale_y_continuous(labels = scales::percent_format())
  }

  if (granularity == "sector") {
    p <- ggplot2::ggplot(plot_data,
                         ggplot2::aes(x = .data$pd_type,
                                      y = .data$pd_value,
                                      fill = .data$pd_type)) +
      ggplot2::geom_bar(stat = "identity", show.legend = FALSE) +
      ggplot2::facet_grid(stats::as.formula(paste(facet_var, "~ ."))) +
      ggplot2::labs(x = "PD type", y = "EAD-weighted PD")
  } else {
    p <- ggplot2::ggplot(plot_data,
                         ggplot2::aes(x = .data$firm_label,
                                      y = .data$pd_value,
                                      fill = .data$pd_type)) +
      ggplot2::geom_bar(stat = "identity",
                        position = ggplot2::position_dodge()) +
      ggplot2::coord_flip() +
      ggplot2::facet_grid(stats::as.formula(paste(facet_var, "~ .")),
                          scales = "free_y", space = "free_y") +
      ggplot2::labs(x = "firm / technology", y = "PD")
  }

  p <- p +
    ggplot2::scale_fill_manual(values = fill_palette, name = "PD type") +
    y_scale +
    TRISK_PLOT_THEME_FUNC() +
    ggplot2::labs(title = "PD integration: baseline, shock, internal, adjusted")
  return(p)
}
