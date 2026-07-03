#' Counterparty EL Adjustment Ranking Table
#'
#' @description
#' Ranks obligors by the size of their climate EL adjustment and renders the
#' top movers as a kableExtra HTML table, styled like
#' [pipeline_trisk_el_sector_breakdown_table()]. Positions are first collapsed
#' to one row per obligor (`company_id`): position count, sector label (the
#' single sector, or "Multiple" when the obligor spans several), summed
#' notional exposure (`exposure_at_default` preferred, `exposure_value_usd`
#' fallback — same preference as the integration aggregates), and summed
#' internal/adjusted/adjustment EL. The signed adjustment is also expressed in
#' bps of the obligor's notional exposure (NA when exposure is zero).
#'
#' The full ranked obligor-level data frame (ALL obligors, not just the
#' displayed `top_n`) is attached as `attr(result, "data")` for export.
#'
#' @param el_portfolio The `$portfolio` element from [integrate_el()] — one row
#'   per company/term/technology with `company_id`, `sector`, `internal_el`,
#'   `trisk_adjusted_el`, `el_adjustment`, and a notional exposure column
#'   (`exposure_at_default` or `exposure_value_usd`). A `company_name` column
#'   is optional and shown in the Company column when present.
#' @param top_n Number of obligors to display. Default 10. Must be >= 1; when
#'   larger than the number of obligors, all obligors are shown.
#' @param rank_by Ranking metric: "abs_adjustment" (default) orders by
#'   `abs(el_adjustment)` descending — the biggest movers in USD terms, both
#'   directions; "adjustment_bps" orders by `abs(adjustment_bps)` descending —
#'   the biggest movers relative to the obligor's own exposure.
#' @return A `knitr_kable` object with the full ranked obligor-level data frame
#'   in `attr(., "data")`.
#' @export
pipeline_trisk_counterparty_rank_table <- function(el_portfolio,
                                                   top_n = 10,
                                                   rank_by = c("abs_adjustment",
                                                               "adjustment_bps")) {
  rank_by <- match.arg(rank_by)

  if (!is.numeric(top_n) || length(top_n) != 1L || is.na(top_n) || top_n < 1) {
    stop("pipeline_trisk_counterparty_rank_table(): top_n must be a single ",
         "number >= 1 (got ", paste(deparse(top_n), collapse = ""), ").",
         call. = FALSE)
  }

  if (!is.data.frame(el_portfolio)) {
    stop("pipeline_trisk_counterparty_rank_table(): el_portfolio must be a ",
         "data frame (the $portfolio element of integrate_el()).",
         call. = FALSE)
  }
  if (nrow(el_portfolio) == 0) {
    stop("pipeline_trisk_counterparty_rank_table(): el_portfolio has zero ",
         "rows; nothing to rank.", call. = FALSE)
  }

  required <- c("company_id", "sector", "internal_el", "trisk_adjusted_el",
                "el_adjustment")
  missing_cols <- setdiff(required, colnames(el_portfolio))
  if (length(missing_cols) > 0) {
    stop("pipeline_trisk_counterparty_rank_table(): missing required columns ",
         "in el_portfolio: ", paste(missing_cols, collapse = ", "),
         call. = FALSE)
  }

  has_name <- "company_name" %in% colnames(el_portfolio)

  # Notional EAD: exposure_at_default (canonical) or exposure_value_usd
  # (fallback) — same preference logic as the integrate.R aggregates. Errors
  # loudly when neither is present.
  work <- el_portfolio |>
    dplyr::mutate(
      .notional = resolve_notional_exposure(
        el_portfolio, "pipeline_trisk_counterparty_rank_table"
      )
    )

  obligors <- work |>
    dplyr::group_by(.data$company_id) |>
    dplyr::summarise(
      n_positions       = dplyr::n(),
      sector            = if (dplyr::n_distinct(.data$sector) == 1L) {
        as.character(.data$sector[1])
      } else {
        "Multiple"
      },
      exposure          = sum(.data$.notional, na.rm = TRUE),
      internal_el       = sum(.data$internal_el, na.rm = TRUE),
      trisk_adjusted_el = sum(.data$trisk_adjusted_el, na.rm = TRUE),
      el_adjustment     = sum(.data$el_adjustment, na.rm = TRUE),
      .groups = "drop"
    )

  if (has_name) {
    obligor_names <- work |>
      dplyr::group_by(.data$company_id) |>
      dplyr::summarise(
        company_name = as.character(.data$company_name[1]),
        .groups = "drop"
      )
    obligors <- obligors |>
      dplyr::left_join(obligor_names, by = "company_id") |>
      dplyr::relocate("company_name", .after = "company_id")
  }

  rank_col <- switch(rank_by,
    abs_adjustment = "el_adjustment",
    adjustment_bps = "adjustment_bps"
  )

  ranked <- obligors |>
    dplyr::mutate(
      # Signed climate delta as a loss rate in bps of the obligor's notional
      # exposure. el_to_bps() guards ead == 0 / NA -> NA and returns a
      # magnitude, so re-attach the sign (same construction as
      # aggregate_el_integration()).
      adjustment_bps = sign(.data$el_adjustment) *
        el_to_bps(.data$el_adjustment, .data$exposure),
      direction = dplyr::case_when(
        .data$el_adjustment >  0.01 ~ "\u2191",  # up arrow: loss worse
        .data$el_adjustment < -0.01 ~ "\u2193",  # down arrow: loss better
        TRUE ~ "="                                 # neutral
      )
    ) |>
    # arrange() puts NA (zero-exposure bps) last in both modes.
    dplyr::arrange(dplyr::desc(abs(.data[[rank_col]]))) |>
    dplyr::mutate(rank = dplyr::row_number())

  top <- ranked |>
    dplyr::slice_head(n = min(as.integer(top_n), nrow(ranked)))

  company_label <- if (has_name) {
    ifelse(
      is.na(top$company_name) | top$company_name == "",
      as.character(top$company_id),
      paste0(top$company_id, " \u2014 ", top$company_name)
    )
  } else {
    as.character(top$company_id)
  }

  display <- top |>
    dplyr::transmute(
      Rank        = .data$rank,
      Company     = company_label,
      Sector      = .data$sector,
      Positions   = format(.data$n_positions),
      Exposure         = sapply(.data$exposure,          format_big_number),
      `Internal EL`    = sapply(.data$internal_el,       format_big_number),
      `Adjusted EL`    = sapply(.data$trisk_adjusted_el, format_big_number),
      # Signed delta: positive (more loss) red, negative (less loss) green.
      `EL Adjustment`  = kableExtra::cell_spec(
        sapply(.data$el_adjustment, format_big_number),
        color = vapply(.data$el_adjustment, sign_color, character(1),
                       positive_is = "red"),
        bold = TRUE
      ),
      `Adjustment (bps)` = sapply(.data$adjustment_bps, format_bps),
      Direction = .data$direction
    )

  result <- display |>
    knitr::kable("html", escape = FALSE, align = "r") |>
    kableExtra::kable_styling(
      bootstrap_options = c("striped", "hover", "condensed")
    )

  # Full ranked obligor-level frame (all obligors, not just top_n) so analysts
  # can export the underlying data.
  attr(result, "data") <- ranked
  result
}
