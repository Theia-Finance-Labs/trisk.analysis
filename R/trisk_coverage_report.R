#' Pre-run TRISK data-coverage report
#'
#' @description
#' Reports which obligors (and how much exposure) TRISK will actually see
#' BEFORE any model run: for every portfolio obligor, whether its `company_id`
#' exists in the asset data and (optionally) the financial data. An obligor is
#' `runnable` when it is present in assets and — if financial data is supplied —
#' also in financials. `company_id` is coerced with `as.character()` on every
#' side before matching, so integer/character key mismatches across inputs
#' still match. Loud by default: emits a `warning()` naming the excluded
#' `company_id`(s) whenever the runnable exposure share falls below 1.
#'
#' This is a data function (plain data frames), not a presentation table —
#' pipe `$by_company` into your own kable/ggplot if you need a display.
#'
#' @param portfolio_data Data frame of loans; requires `company_id` and
#'   `exposure_value_usd`. `company_name` and `term` are optional
#'   (`company_name` is carried through, NA-filled when absent).
#' @param assets_data Data frame of TRISK production assets; requires
#'   `company_id`.
#' @param financial_data Optional data frame of TRISK financial features;
#'   requires `company_id` when supplied. NULL (default) skips the financials
#'   check: `in_financials` is NA and runnability is driven by assets only.
#'
#' @return A list with two plain tibbles:
#' \describe{
#'   \item{by_company}{One row per obligor: `company_id` (character),
#'     `company_name` (NA when absent from the input), `n_loans`,
#'     `exposure_value_usd` (summed across loans), `in_assets` (logical),
#'     `in_financials` (logical; NA when `financial_data` is NULL), and
#'     `runnable = in_assets & (in_financials | is.na(in_financials))`.}
#'   \item{summary}{One row: `n_loans`, `n_obligors`, `n_obligors_in_assets`,
#'     `n_obligors_in_financials` (NA when `financial_data` is NULL),
#'     `n_obligors_runnable`, `exposure_total_usd`, `exposure_runnable_usd`,
#'     `exposure_coverage_share` (runnable / total exposure; NA when total
#'     exposure is 0).}
#' }
#' @export
#' @examples
#' portfolio <- data.frame(
#'   company_id         = c("C1", "C1", "C2"),
#'   exposure_value_usd = c(100, 50, 200)
#' )
#' assets <- data.frame(company_id = c("C1", "C2"))
#' report <- trisk_coverage_report(portfolio, assets)
#' report$summary$exposure_coverage_share # 1: everything is runnable
trisk_coverage_report <- function(portfolio_data,
                                  assets_data,
                                  financial_data = NULL) {
  # -- fail-fast validation ---------------------------------------------------
  required_portfolio_cols <- c("company_id", "exposure_value_usd")
  missing_cols <- setdiff(required_portfolio_cols, colnames(portfolio_data))
  if (length(missing_cols) > 0) {
    stop("trisk_coverage_report(): missing required columns in portfolio_data: ",
         paste(missing_cols, collapse = ", "))
  }
  if (nrow(portfolio_data) == 0) {
    stop("trisk_coverage_report(): portfolio_data has zero rows; ",
         "nothing to report coverage on.")
  }
  if (!"company_id" %in% colnames(assets_data)) {
    stop("trisk_coverage_report(): missing required columns in assets_data: ",
         "company_id")
  }
  if (!is.null(financial_data) && !"company_id" %in% colnames(financial_data)) {
    stop("trisk_coverage_report(): missing required columns in financial_data: ",
         "company_id")
  }

  # Match keys are character on every side: an integer company_id in the
  # portfolio must still hit a character company_id in assets/financials.
  asset_ids <- unique(as.character(assets_data$company_id))
  financial_ids <- if (is.null(financial_data)) {
    NULL
  } else {
    unique(as.character(financial_data$company_id))
  }

  has_company_name <- "company_name" %in% colnames(portfolio_data)

  # -- one row per obligor ----------------------------------------------------
  by_company <- portfolio_data |>
    dplyr::mutate(
      company_id = as.character(.data$company_id),
      company_name = if (has_company_name) {
        as.character(.data$company_name)
      } else {
        NA_character_
      }
    ) |>
    dplyr::group_by(.data$company_id) |>
    dplyr::summarise(
      company_name       = first_non_na_chr(.data$company_name),
      n_loans            = dplyr::n(),
      exposure_value_usd = sum(.data$exposure_value_usd, na.rm = TRUE),
      .groups = "drop"
    ) |>
    dplyr::mutate(
      in_assets = .data$company_id %in% asset_ids,
      # NA (not FALSE) when no financial_data: "unchecked", not "missing".
      in_financials = if (is.null(financial_ids)) {
        NA
      } else {
        .data$company_id %in% financial_ids
      },
      # NA in_financials must not veto runnability: NA | TRUE == TRUE.
      runnable = .data$in_assets &
        (.data$in_financials | is.na(.data$in_financials))
    )

  # -- one-row portfolio summary ----------------------------------------------
  exposure_total_usd <- sum(by_company$exposure_value_usd)
  exposure_runnable_usd <- sum(by_company$exposure_value_usd[by_company$runnable])
  exposure_coverage_share <- if (exposure_total_usd == 0) {
    NA_real_
  } else {
    exposure_runnable_usd / exposure_total_usd
  }

  summary <- tibble::tibble(
    n_loans                  = sum(by_company$n_loans),
    n_obligors               = nrow(by_company),
    n_obligors_in_assets     = sum(by_company$in_assets),
    n_obligors_in_financials = if (is.null(financial_ids)) {
      NA_integer_
    } else {
      sum(by_company$in_financials)
    },
    n_obligors_runnable      = sum(by_company$runnable),
    exposure_total_usd       = exposure_total_usd,
    exposure_runnable_usd    = exposure_runnable_usd,
    exposure_coverage_share  = exposure_coverage_share
  )

  # Loud by default (package convention): a silent coverage gap would surface
  # only after a full model run as unexplained missing exposure.
  if (!is.na(exposure_coverage_share) && exposure_coverage_share < 1) {
    excluded_ids <- by_company$company_id[!by_company$runnable]
    warning(
      "trisk_coverage_report(): ", length(excluded_ids),
      " obligor(s) not runnable \u2014 TRISK will only see ",
      sprintf("%.1f%%", exposure_coverage_share * 100),
      " of portfolio exposure. Excluded company_id(s): ",
      paste(excluded_ids, collapse = ", "),
      call. = FALSE
    )
  }

  list(
    summary    = summary,
    by_company = by_company
  )
}

# Internal - first non-NA value of a character vector, NA_character_ when the
# vector is all-NA (e.g. company_name absent from the portfolio input).
first_non_na_chr <- function(x) {
  hit <- x[!is.na(x)]
  if (length(hit) == 0) NA_character_ else hit[[1]]
}
