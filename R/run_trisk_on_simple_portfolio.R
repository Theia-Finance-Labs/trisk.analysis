#' Run TRISK Model on Simple Portfolio
#'
#' @description
#' Runs the TRISK model on a simple portfolio that has only
#' \code{company_id}, \code{company_name}, \code{exposure_value_usd}, \code{term},
#' and \code{loss_given_default}. In this company-level shape no
#' \code{country_iso2} is required; companies are matched to assets by
#' \code{company_id} across all countries.
#' Reuses the same TRISK run and join logic as \code{\link{run_trisk_on_portfolio}},
#' with join keys \code{company_id} and \code{term}.
#'
#' If the portfolio is already technology-resolved (it additionally carries
#' non-NA \code{sector}, \code{technology} and \code{country_iso2} on every row),
#' \code{country_iso2} becomes required (it keys the technology-grain asset
#' match), and each loan
#' row is matched, joined and exposure-allocated AT its own \code{(sector,
#' technology)} grain: the join keys also include \code{sector}/\code{technology}
#' and the debtor exposure is split across its technologies by baseline-NPV share
#' (\code{\link{add_exposure_share_from_npv_row_level}}). This keeps expected loss
#' distinct across a debtor's technologies instead of collapsing it to one value.
#'
#' @param assets_data Data frame containing asset information.
#' @param scenarios_data Data frame containing scenario information.
#' @param financial_data Data frame containing financial information.
#' @param carbon_data Data frame containing carbon price information.
#' @param portfolio_data Data frame with columns \code{company_id}, \code{company_name},
#'   \code{exposure_value_usd}, \code{term}, \code{loss_given_default} (see
#'   \code{\link{check_portfolio_simple}}). Basel mapping:
#'   \code{exposure_value_usd} = EAD (exposure at default; equals the drawn amount
#'   as no undrawn/CCF is modelled), \code{loss_given_default} = LGD,
#'   \code{term} = effective maturity M (years), used as the PD-lookup horizon.
#' @param baseline_scenario String specifying the name of the baseline scenario.
#' @param target_scenario String specifying the name of the shock scenario.
#' @param ... Additional arguments forwarded to
#'   \code{\link[trisk.model]{run_trisk_model}}. The forwarded arguments and their
#'   defaults are:
#'   \itemize{
#'     \item \code{scenario_geography} (default \code{"Global"}): region(s) to compute results for.
#'     \item \code{carbon_price_model} (default \code{"no_carbon_tax"}): NGFS carbon-price pathway ("no_carbon_tax" to skip).
#'     \item \code{risk_free_rate} (default \code{0.045}): risk-free rate used in the Merton PD model.
#'     \item \code{discount_rate} (default \code{0.09}): DCF discount rate on dividends.
#'     \item \code{growth_rate} (default \code{0.03}): terminal growth rate of profits.
#'     \item \code{div_netprofit_prop_coef} (default \code{1}): dividend pass-through coefficient.
#'     \item \code{shock_year} (default \code{2030}): year the policy shock is applied.
#'     \item \code{market_passthrough_power} (default \code{0.6}): share of the carbon tax passed to consumers in the Power sector.
#'     \item \code{market_passthrough_primary} (default \code{0.9}): share of the carbon tax passed to consumers in primary/upstream sectors (e.g. Oil&Gas, Coal).
#'   }
#'
#' @return A named list with:
#' \itemize{
#'   \item \code{portfolio_results_tech_detail}: company/term/sector/technology-level
#'     details. Basel-aligned columns: \code{exposure_at_default} (EAD, the
#'     NPV-share allocated exposure), \code{lgd_weighted_exposure} (EAD*LGD), and
#'     \code{expected_loss_*} (EL = EAD*LGD*PD).
#'   \item \code{portfolio_results}: portfolio-level results re-aggregated to input-row shape.
#' }
#' @export
#'
run_trisk_on_simple_portfolio <- function(assets_data,
                                         scenarios_data,
                                         financial_data,
                                         carbon_data,
                                         portfolio_data,
                                         baseline_scenario,
                                         target_scenario,
                                         ...) {
  assets_data <- assets_data |>
    dplyr::mutate(
      asset_id = as.character(.data$asset_id),
      company_id = as.character(.data$company_id)
    )
  financial_data <- financial_data |>
    dplyr::mutate(company_id = as.character(.data$company_id))

  portfolio_data <- portfolio_data |>
    dplyr::mutate(
      company_id = as.character(.data$company_id),
      .portfolio_index = dplyr::row_number()
    )

  check_portfolio_simple(portfolio_data)
  warn_scenario_family_mismatch(baseline_scenario, target_scenario)  # NM1

  # RL: detect a technology-resolved (row-level) portfolio, i.e. one that already
  # carries non-empty sector AND technology. Such a portfolio is matched, joined
  # and exposure-allocated AT the technology grain; a company-level portfolio
  # keeps the original company-level fan-out behaviour.
  sector_populated <- "sector" %in% colnames(portfolio_data) &&
    !all(is.na(portfolio_data$sector))
  technology_populated <- "technology" %in% colnames(portfolio_data) &&
    !all(is.na(portfolio_data$technology))

  # Reject a half-resolved portfolio (exactly one of sector/technology populated):
  # silently treating it as company-level would drop the populated dimension. The
  # input is either technology-resolved (provide BOTH) or company-level (NEITHER).
  if (sector_populated != technology_populated) {
    stop("Ambiguous portfolio: exactly one of 'sector' / 'technology' is populated. ",
         "Provide BOTH columns (a technology-resolved/row-level portfolio) or NEITHER ",
         "(a company-level portfolio).", call. = FALSE)
  }
  is_row_level <- sector_populated && technology_populated

  if (is_row_level) {
    # Fail fast on an ambiguous/partial technology-resolved portfolio. The
    # sector/technology join below is an inner join and would otherwise SILENTLY
    # drop loans whose sector/technology is NA, and country_iso2 is mandatory for
    # the technology-grain asset match (a missing column would error opaquely
    # inside dplyr). Validate explicitly with actionable messages instead.
    if (any(is.na(portfolio_data$sector)) || any(is.na(portfolio_data$technology))) {
      stop("A technology-resolved (row-level) portfolio must have non-NA 'sector' and ",
           "'technology' on every row. Found NA values; split the company-level rows ",
           "into their own portfolio or fill in sector/technology.", call. = FALSE)
    }
    if (!"country_iso2" %in% colnames(portfolio_data) || any(is.na(portfolio_data$country_iso2))) {
      stop("A technology-resolved (row-level) portfolio requires a non-NA 'country_iso2' ",
           "column (used to match assets at the technology grain). ",
           "See ?run_trisk_on_simple_portfolio.", call. = FALSE)
    }

    portfolio_data <- portfolio_data |>
      dplyr::mutate(
        country_iso2 = as.character(.data$country_iso2),
        sector = as.character(.data$sector),
        technology = as.character(.data$technology)
      )

    # Match assets to the exact technologies present in the portfolio, and scope
    # to the scenario's production-year window (later NGFS vintages start after
    # the bundled assets' first years).
    asset_match <- portfolio_data |>
      dplyr::distinct(.data$company_id, .data$country_iso2, .data$sector, .data$technology)

    assets_data_filtered <- assets_data |>
      dplyr::inner_join(asset_match, by = c("company_id", "country_iso2", "sector", "technology")) |>
      dplyr::filter(
        .data$production_year >= min(scenarios_data$scenario_year, na.rm = TRUE),
        .data$production_year <= max(scenarios_data$scenario_year, na.rm = TRUE)
      )

    # A row-level portfolio whose (company, country, sector, technology) tuples
    # match no assets would otherwise hand run_trisk_model an empty frame and
    # fail deep in the engine; surface it here.
    if (nrow(assets_data_filtered) == 0) {
      stop("No assets matched the row-level portfolio on ",
           "(company_id, country_iso2, sector, technology) within the scenario ",
           "production-year window. Check that the portfolio's sector/technology/",
           "country values exist in assets_data.", call. = FALSE)
    }

    # Surface PARTIAL misses: a tuple with no matching asset gets no TRISK output
    # (NA risk metrics) and its exposure is silently redistributed across the
    # debtor's matched technologies by the NPV-share allocator. Warn, don't hide.
    matched_tuples <- assets_data_filtered |>
      dplyr::distinct(.data$company_id, .data$country_iso2, .data$sector, .data$technology)
    unmatched <- dplyr::anti_join(
      asset_match, matched_tuples,
      by = c("company_id", "country_iso2", "sector", "technology")
    )
    if (nrow(unmatched) > 0) {
      unmatched_desc <- paste0(
        unmatched$company_id, "/", unmatched$country_iso2, "/",
        unmatched$sector, "/", unmatched$technology
      )
      warning("run_trisk_on_simple_portfolio(): ", nrow(unmatched), " row-level ",
              "(company_id, country_iso2, sector, technology) tuple(s) matched no assets ",
              "in the scenario production-year window and receive NA TRISK metrics; their ",
              "exposure is redistributed across the debtor's matched technologies. ",
              "Affected tuple(s): ", paste(unmatched_desc, collapse = "; "), call. = FALSE)
    }

    # The simple runner's TRISK aggregation drops country_iso2, so the join cannot
    # tell two countries' rows apart: a debtor holding the same (sector, technology,
    # term) in >1 country would have its NPV summed across countries and the
    # NPV-share split would be approximate. Flag it rather than misallocate silently.
    multi_country <- portfolio_data |>
      dplyr::distinct(.data$company_id, .data$sector, .data$technology, .data$term, .data$country_iso2) |>
      dplyr::count(.data$company_id, .data$sector, .data$technology, .data$term, name = "n_country") |>
      dplyr::filter(.data$n_country > 1)
    if (nrow(multi_country) > 0) {
      warning("run_trisk_on_simple_portfolio(): the same (company_id, sector, technology, ",
              "term) appears in multiple countries; the simple runner aggregates TRISK NPV ",
              "across countries, so the per-country NPV-share split is approximate. Use ",
              "run_trisk_on_portfolio() for country-resolved allocation. Affected ",
              "company_id(s): ", paste(unique(multi_country$company_id), collapse = ", "),
              call. = FALSE)
    }
  } else {
    # Company-level portfolio: drop any stray sector/technology columns so they
    # cannot collide with the model output's columns during the (company_id, term)
    # join (which would silently re-introduce the grain-collapse bug). This path
    # fans exposure across the company's technologies by NPV share and takes
    # sector/technology FROM the model, not from the input.
    portfolio_data <- portfolio_data |>
      dplyr::select(-dplyr::any_of(c("sector", "technology")))

    # Match portfolio companies to assets by company_id (obtain country_iso2 from assets)
    portfolio_matched_companies <- portfolio_data |>
      dplyr::filter(!is.na(.data$company_id)) |>
      dplyr::distinct(.data$company_id) |>
      dplyr::inner_join(
        assets_data |> dplyr::distinct(.data$company_id, .data$country_iso2),
        by = "company_id"
      )

    assets_data_filtered <- assets_data |>
      dplyr::inner_join(portfolio_matched_companies, by = c("company_id", "country_iso2"))
  }

  cat("-- Start Trisk")
  st_results <- trisk.model::run_trisk_model(
    assets_data = assets_data_filtered,
    scenarios_data = scenarios_data,
    financial_data = financial_data,
    carbon_data = carbon_data,
    baseline_scenario = baseline_scenario,
    target_scenario = target_scenario,
    ...
  )

  npv_results <- st_results$npv_results |>
    dplyr::mutate(
      asset_id = as.character(.data$asset_id),
      company_id = as.character(.data$company_id)
    )
  pd_results <- st_results$pd_results |>
    dplyr::mutate(company_id = as.character(.data$company_id))

  # D1: warn (don't silently drop) when a portfolio term is outside the Merton grid.
  warn_terms_outside_grid(portfolio_data, pd_results)

  trisk_agg <- aggregate_trisk_outputs_simple(npv_results, pd_results)
  joined_data <- join_simple_portfolio_to_trisk(portfolio_data, trisk_agg)
  joined_data <- if (is_row_level) {
    add_exposure_share_from_npv_row_level(joined_data)
  } else {
    add_exposure_share_from_npv(joined_data)
  }
  joined_data <- compute_simple_portfolio_metrics(joined_data)

  # Portfolio output: aggregate back to input-row shape.
  portfolio_results <- if (is_row_level) {
    aggregate_simple_portfolio_results_row_level(joined_data)
  } else {
    aggregate_simple_portfolio_results(joined_data)
  }

  # Detail output: keep share-level columns and drop original exposure column.
  portfolio_results_tech_detail <- joined_data |>
    dplyr::select(-"exposure_value_usd")

  # Remove internal index from returned objects.
  portfolio_results_tech_detail <- portfolio_results_tech_detail |>
    dplyr::select(-".portfolio_index")
  portfolio_results <- portfolio_results |>
    dplyr::select(-".portfolio_index")

  out <- list(
    portfolio_results_tech_detail = portfolio_results_tech_detail,
    portfolio_results = portfolio_results
  )
  # A1: attach the audit-trail / reproducibility record (attribute keeps the
  # documented two-element return shape intact).
  attr(out, "trisk_run_meta") <- build_trisk_run_meta(
    baseline_scenario = baseline_scenario,
    target_scenario   = target_scenario,
    run_id            = unique(stats::na.omit(pd_results$run_id)),
    extra_args        = list(...)
  )
  return(out)
}



#' Check Simple Portfolio
#'
#' @description
#' Validates that the portfolio data has the columns required for a simple portfolio:
#' \code{company_id}, \code{company_name}, \code{exposure_value_usd}, \code{term},
#' \code{loss_given_default}. No \code{country_iso2} is required.
#'
#' @param portfolio_data Data frame containing portfolio information.
#' @return The input \code{portfolio_data} (invisibly).
#' @export
check_portfolio_simple <- function(portfolio_data) {
  required <- c("company_id", "company_name", "exposure_value_usd", "term", "loss_given_default")
  if (!all(required %in% colnames(portfolio_data))) {
    missing <- setdiff(required, colnames(portfolio_data))
    stop("Missing columns in portfolio_data: ", paste(missing, collapse = ", "))
  }
  invisible(portfolio_data)
}


#' Compute exposure shares from baseline NPV
#'
#' @description
#' Allocates \code{exposure_value_usd} to assets using each asset baseline NPV share.
#' It mirrors the Python logic: compute run-level shares, average exposure share after
#' dropping \code{run_id}, then re-scale so each original portfolio row keeps its total
#' exposure. Non-negative guard: negative technology NPVs are clamped to 0 and a
#' company whose total baseline NPV is non-positive is split equally across its
#' technologies (with a warning), so allocated exposure stays non-negative and
#' still reconciles to the original loan totals.
#'
#' @param portfolio_results Output of \code{run_trisk_on_simple_portfolio} before share allocation.
#'
#' @return Input dataframe with an additional \code{exposure_value_usd_share} column.
#' @export
add_exposure_share_from_npv <- function(portfolio_results) {
  grouping_keys <- c(
    ".portfolio_index", "company_id", "company_name", "term", "loss_given_default",
    "sector", "technology"
  )
  grouping_keys <- grouping_keys[grouping_keys %in% colnames(portfolio_results)]

  # G(NPV): NPV-share allocation needs non-negative weights. A negative
  # technology NPV would allocate negative exposure, and an all-non-positive
  # company NPV would silently drop the loan from every EAD-weighted aggregate.
  # Guard: clamp component NPVs to >= 0 for the share; if a company's clamped
  # total is 0 (every technology non-positive), fall back to an equal split.
  df <- portfolio_results |>
    dplyr::group_by(.data$.portfolio_index, .data$run_id) |>
    dplyr::mutate(
      has_trisk_npv = any(!is.na(.data$net_present_value_baseline)),
      npv_pos       = pmax(.data$net_present_value_baseline, 0),
      total_pos     = sum(.data$npv_pos, na.rm = TRUE),
      n_tech        = dplyr::n(),
      npv_share = dplyr::case_when(
        !.data$has_trisk_npv ~ NA_real_,
        .data$total_pos > 0  ~ .data$npv_pos / .data$total_pos,
        TRUE                 ~ 1 / .data$n_tech
      ),
      exposure_value_usd_share_run = .data$exposure_value_usd * .data$npv_share
    ) |>
    dplyr::ungroup()

  # Surface the company/run groups where the guard bit, so the fallback is visible.
  flagged <- portfolio_results |>
    dplyr::group_by(.data$.portfolio_index, .data$run_id, .data$company_id) |>
    dplyr::summarise(
      bit = any(.data$net_present_value_baseline < 0, na.rm = TRUE) ||
        (any(!is.na(.data$net_present_value_baseline)) &&
          sum(pmax(.data$net_present_value_baseline, 0), na.rm = TRUE) == 0),
      .groups = "drop"
    ) |>
    dplyr::filter(.data$bit)
  if (nrow(flagged) > 0) {
    warning("add_exposure_share_from_npv(): non-positive baseline NPV in ",
            length(unique(flagged$company_id)), " company(ies); negative ",
            "technology NPVs were clamped to 0 and all-non-positive companies were ",
            "split equally across technologies. Affected company_id(s): ",
            paste(unique(flagged$company_id), collapse = ", "), call. = FALSE)
  }

  grouped <- df |>
    dplyr::group_by(dplyr::across(dplyr::all_of(grouping_keys))) |>
    dplyr::summarise(
      avg_exposure_value_usd_share = dplyr::if_else(
        all(is.na(.data$exposure_value_usd_share_run)),
        NA_real_,
        mean(.data$exposure_value_usd_share_run, na.rm = TRUE)
      ),
      .groups = "drop"
    )

  original_exposure <- portfolio_results |>
    dplyr::group_by(.data$.portfolio_index, .data$company_id, .data$company_name, .data$term, .data$loss_given_default) |>
    dplyr::summarise(exposure_value_usd = mean(.data$exposure_value_usd, na.rm = TRUE), .groups = "drop")

  grouped <- grouped |>
    dplyr::left_join(
      original_exposure,
      by = c(".portfolio_index", "company_id", "company_name", "term", "loss_given_default")
    ) |>
    dplyr::group_by(.data$.portfolio_index, .data$company_id, .data$company_name, .data$term, .data$loss_given_default) |>
    dplyr::mutate(
      grouped_total = dplyr::if_else(
        all(is.na(.data$avg_exposure_value_usd_share)),
        NA_real_,
        sum(.data$avg_exposure_value_usd_share, na.rm = TRUE)
      )
    ) |>
    dplyr::ungroup() |>
    dplyr::mutate(
      scaling_factor = dplyr::if_else(
        is.na(.data$grouped_total),
        NA_real_,
        dplyr::if_else(.data$grouped_total == 0, 0, .data$exposure_value_usd / .data$grouped_total)
      ),
      exposure_value_usd_share = .data$avg_exposure_value_usd_share * .data$scaling_factor
    ) |>
    dplyr::select(dplyr::all_of(grouping_keys), "exposure_value_usd_share")

  portfolio_results |>
    dplyr::left_join(grouped, by = grouping_keys)
}


#' Allocate exposure across a technology-resolved portfolio by NPV share
#'
#' @description
#' Row-level counterpart of \code{\link{add_exposure_share_from_npv}} for
#' portfolios that already carry \code{sector}/\code{technology}. Exposure is
#' anchored at the debtor / country / term / LGD level first (so a company
#' exposure that is repeated across its technology rows is de-duplicated, not
#' double-counted) and then split across technologies by baseline-NPV share.
#' Same non-negative guard as the company-level allocator: negative technology
#' NPVs are clamped to 0 and an all-non-positive company is split equally across
#' its technologies (with a warning). The per-debtor exposure still reconciles to
#' the original loan total.
#'
#' @param portfolio_results Joined portfolio/TRISK data carrying
#'   \code{sector}/\code{technology} and \code{net_present_value_baseline}.
#'
#' @return Input dataframe with an additional \code{exposure_value_usd_share} column.
#' @export
add_exposure_share_from_npv_row_level <- function(portfolio_results) {
  # Anchor exposure at the debtor/country/term/LGD grain; split it across the
  # technologies that sit under that grain. .portfolio_index is deliberately NOT
  # a grouping key here (each technology is its own input row), so the NPV split
  # happens ACROSS a debtor's technologies rather than within a single row.
  # Anchor on the debtor KEY (company_id), not company_name: company_name is a
  # descriptive label, not a TRISK key, and inconsistent/missing names for the
  # same company_id would split one debtor into several groups, each then
  # receiving the full loan exposure (breaking conservation). company_name is
  # still carried through to the output via the original portfolio rows.
  exposure_group_keys <- c("company_id", "country_iso2", "term", "loss_given_default")
  exposure_group_keys <- exposure_group_keys[exposure_group_keys %in% colnames(portfolio_results)]

  detail_cols <- c("sector", "technology")
  detail_cols <- detail_cols[
    detail_cols %in% colnames(portfolio_results) &
      !vapply(detail_cols, function(col) all(is.na(portfolio_results[[col]])), logical(1))
  ]
  grouping_keys <- c(exposure_group_keys, detail_cols)

  # The de-duplication below (mean of exposure_value_usd per debtor/country/term/
  # LGD) assumes the loan exposure was REPEATED across the technology rows. If a
  # debtor group instead carries genuinely distinct per-technology exposures, the
  # mean discards that information silently, so surface it rather than swallow it.
  distinct_exposure <- portfolio_results |>
    dplyr::group_by(dplyr::across(dplyr::all_of(exposure_group_keys))) |>
    dplyr::summarise(n_exp = dplyr::n_distinct(.data$exposure_value_usd), .groups = "drop") |>
    dplyr::filter(.data$n_exp > 1)
  if (nrow(distinct_exposure) > 0) {
    warning("add_exposure_share_from_npv_row_level(): ", nrow(distinct_exposure),
            " debtor/term group(s) carry DIFFERENT exposure_value_usd across their ",
            "technology rows; the row-level allocator expects the loan exposure to be ",
            "repeated and uses the group mean. Affected company_id(s): ",
            paste(unique(distinct_exposure$company_id), collapse = ", "), call. = FALSE)
  }

  # G(NPV): same non-negative guard as add_exposure_share_from_npv(). A negative
  # technology NPV would allocate negative exposure; an all-non-positive company
  # would drop the loan from every EAD-weighted aggregate. Clamp components to
  # >= 0; if a company's clamped total is 0, fall back to an equal split.
  df <- portfolio_results |>
    dplyr::group_by(.data$run_id, dplyr::across(dplyr::all_of(exposure_group_keys))) |>
    dplyr::mutate(
      has_trisk_npv = any(!is.na(.data$net_present_value_baseline)),
      npv_pos       = pmax(.data$net_present_value_baseline, 0),
      total_pos     = sum(.data$npv_pos, na.rm = TRUE),
      n_tech        = dplyr::n(),
      # De-duplicate the (possibly repeated) loan exposure to ONE figure per
      # debtor/country/term/LGD before splitting it across technologies.
      group_exposure_value_usd = mean(.data$exposure_value_usd, na.rm = TRUE),
      npv_share = dplyr::case_when(
        !.data$has_trisk_npv ~ NA_real_,
        .data$total_pos > 0  ~ .data$npv_pos / .data$total_pos,
        TRUE                 ~ 1 / .data$n_tech
      ),
      exposure_value_usd_share_run = .data$group_exposure_value_usd * .data$npv_share
    ) |>
    dplyr::ungroup()

  # Surface the debtor/run groups where the guard bit, so the fallback is visible.
  bit_groups <- portfolio_results |>
    dplyr::group_by(.data$run_id, dplyr::across(dplyr::all_of(exposure_group_keys))) |>
    dplyr::summarise(
      bit = any(.data$net_present_value_baseline < 0, na.rm = TRUE) ||
        (any(!is.na(.data$net_present_value_baseline)) &&
          sum(pmax(.data$net_present_value_baseline, 0), na.rm = TRUE) == 0),
      .groups = "drop"
    ) |>
    dplyr::filter(.data$bit)
  if (nrow(bit_groups) > 0) {
    warning("add_exposure_share_from_npv_row_level(): non-positive baseline NPV in ",
            length(unique(bit_groups$company_id)), " company(ies); negative ",
            "technology NPVs were clamped to 0 and all-non-positive companies were ",
            "split equally across technologies. Affected company_id(s): ",
            paste(unique(bit_groups$company_id), collapse = ", "), call. = FALSE)
  }

  grouped <- df |>
    dplyr::group_by(dplyr::across(dplyr::all_of(grouping_keys))) |>
    dplyr::summarise(
      avg_exposure_value_usd_share = dplyr::if_else(
        all(is.na(.data$exposure_value_usd_share_run)),
        NA_real_,
        mean(.data$exposure_value_usd_share_run, na.rm = TRUE)
      ),
      .groups = "drop"
    )

  original_exposure <- portfolio_results |>
    dplyr::group_by(dplyr::across(dplyr::all_of(exposure_group_keys))) |>
    dplyr::summarise(
      exposure_value_usd = mean(.data$exposure_value_usd, na.rm = TRUE),
      .groups = "drop"
    )

  grouped <- grouped |>
    dplyr::left_join(original_exposure, by = exposure_group_keys) |>
    dplyr::group_by(dplyr::across(dplyr::all_of(exposure_group_keys))) |>
    dplyr::mutate(
      grouped_total = dplyr::if_else(
        all(is.na(.data$avg_exposure_value_usd_share)),
        NA_real_,
        sum(.data$avg_exposure_value_usd_share, na.rm = TRUE)
      )
    ) |>
    dplyr::ungroup() |>
    dplyr::mutate(
      scaling_factor = dplyr::if_else(
        is.na(.data$grouped_total),
        NA_real_,
        dplyr::if_else(.data$grouped_total == 0, 0, .data$exposure_value_usd / .data$grouped_total)
      ),
      exposure_value_usd_share = .data$avg_exposure_value_usd_share * .data$scaling_factor
    ) |>
    dplyr::select(dplyr::all_of(grouping_keys), "exposure_value_usd_share")

  portfolio_results |>
    dplyr::left_join(grouped, by = grouping_keys)
}


#' Aggregate technology-resolved portfolio details back to input-row shape
#'
#' @description
#' Row-level counterpart of \code{\link{aggregate_simple_portfolio_results}}.
#' Collapses each input portfolio row (\code{.portfolio_index}) back to one row,
#' retaining its \code{sector}/\code{technology} identity (unlike the
#' company-level aggregator, which drops them).
#'
#' @param portfolio_results_detailed Detailed technology-resolved output before
#'   dropping \code{exposure_value_usd}.
#'
#' @return Portfolio output with one row per input portfolio row, keeping sector/technology.
#' @export
aggregate_simple_portfolio_results_row_level <- function(portfolio_results_detailed) {
  id_cols <- c("company_id", "company_name", "country_iso2", "sector", "technology", "term", "loss_given_default")
  id_cols <- id_cols[id_cols %in% colnames(portfolio_results_detailed)]

  portfolio_results_detailed |>
    dplyr::group_by(.data$.portfolio_index) |>
    dplyr::summarise(
      dplyr::across(dplyr::all_of(id_cols), dplyr::first),
      exposure_value_usd = dplyr::first(.data$exposure_value_usd),
      exposure_loss_shock_usd = if (all(is.na(.data$exposure_share_loss_usd))) NA_real_ else sum(.data$exposure_share_loss_usd, na.rm = TRUE),
      expected_loss_baseline = if (all(is.na(.data$expected_loss_baseline))) NA_real_ else sum(.data$expected_loss_baseline, na.rm = TRUE),
      expected_loss_shock = if (all(is.na(.data$expected_loss_shock))) NA_real_ else sum(.data$expected_loss_shock, na.rm = TRUE),
      expected_loss_difference = if (all(is.na(.data$expected_loss_difference))) NA_real_ else sum(.data$expected_loss_difference, na.rm = TRUE),
      .groups = "drop"
    ) |>
    dplyr::mutate(
      exposure_change_percent = dplyr::if_else(
        is.na(.data$exposure_value_usd) | .data$exposure_value_usd == 0,
        NA_real_,
        .data$exposure_loss_shock_usd / .data$exposure_value_usd
      )
    ) |>
    dplyr::relocate("exposure_change_percent", .after = "exposure_loss_shock_usd")
}


#' Aggregate simple portfolio input rows
#'
#' @param portfolio_data A simple portfolio dataframe.
#'
#' @return Portfolio aggregated at company/term/lgd level.
#' @export
aggregate_simple_portfolio <- function(portfolio_data) {
  portfolio_data |>
    dplyr::group_by(.data$company_id, .data$company_name, .data$term, .data$loss_given_default) |>
    dplyr::summarise(
      exposure_value_usd = sum(.data$exposure_value_usd, na.rm = TRUE),
      .groups = "drop"
    )
}


#' Aggregate TRISK outputs for simple portfolio analysis
#'
#' @param npv_results NPV results from \code{trisk.model::run_trisk_model()}.
#' @param pd_results PD results from \code{trisk.model::run_trisk_model()}.
#'
#' @return TRISK outputs aggregated without asset/country dimensions.
#' @export
aggregate_trisk_outputs_simple <- function(npv_results, pd_results) {
  npv_agg <- npv_results |>
    dplyr::group_by(.data$run_id, .data$company_id, .data$sector, .data$technology) |>
    dplyr::summarise(
      # Preserve NA for all-NA groups (symmetry with the full runner's X1 helper);
      # collapsing to 0 would turn missing model output into a real zero NPV.
      net_present_value_baseline = if (all(is.na(.data$net_present_value_baseline))) {
        NA_real_
      } else {
        sum(.data$net_present_value_baseline, na.rm = TRUE)
      },
      net_present_value_shock = if (all(is.na(.data$net_present_value_shock))) {
        NA_real_
      } else {
        sum(.data$net_present_value_shock, na.rm = TRUE)
      },
      .groups = "drop"
    )

  pd_agg <- pd_results |>
    dplyr::group_by(.data$run_id, .data$company_id, .data$sector, .data$term) |>
    dplyr::summarise(
      pd_baseline = stats::median(.data$pd_baseline, na.rm = TRUE),
      pd_shock = stats::median(.data$pd_shock, na.rm = TRUE),
      .groups = "drop"
    )

  dplyr::inner_join(
    npv_agg,
    pd_agg,
    by = c("run_id", "company_id", "sector"),
    relationship = "many-to-many"
  )
}


#' Join simple portfolio to aggregated TRISK outputs
#'
#' @description
#' Joins the portfolio to the aggregated TRISK outputs. A company-level (simple)
#' portfolio keys only on \code{company_id} and \code{term}, so a single loan
#' fans out across the company's technologies (exposure is later split by NPV
#' share). A technology-resolved (row-level) portfolio that already carries
#' \code{sector}/\code{technology} ALSO keys on those columns, so each loan row
#' matches only its own \code{(sector, technology)} TRISK row. Keying on them
#' additionally prevents the silent \code{sector.x}/\code{sector.y} column
#' collision that previously collapsed expected loss to one value per debtor.
#'
#' @param portfolio_data Simple or technology-resolved portfolio.
#' @param trisk_agg Aggregated TRISK outputs.
#'
#' @return Joined dataframe at company/term/lgd/sector/technology level.
#' @export
join_simple_portfolio_to_trisk <- function(portfolio_data, trisk_agg) {
  join_keys <- c("company_id", "term")
  for (k in c("sector", "technology")) {
    if (k %in% colnames(portfolio_data) && k %in% colnames(trisk_agg)) {
      join_keys <- c(join_keys, k)
    }
  }
  portfolio_data |>
    dplyr::left_join(
      trisk_agg,
      by = join_keys,
      relationship = "many-to-many"
    )
}


#' Compute value-change and expected-loss metrics on exposure shares
#'
#' @param analysis_data Analysis dataset with exposure shares.
#'
#' @return Analysis dataset with additional metrics columns.
#' @export
compute_simple_portfolio_metrics <- function(analysis_data) {
  analysis_data |>
    dplyr::mutate(
      net_present_value_difference = .data$net_present_value_shock - .data$net_present_value_baseline,
      net_present_value_change = dplyr::if_else(
        is.na(.data$net_present_value_baseline) | .data$net_present_value_baseline == 0,
        0,
        .data$net_present_value_difference / .data$net_present_value_baseline
      ),
      exposure_share_loss_usd = .data$net_present_value_change * .data$exposure_value_usd_share,
      # Basel decomposition: EAD (exposure at default) is the gross allocated
      # exposure BEFORE the LGD haircut; LGD is a fraction OF EAD. So the
      # loss-given-default amount is EAD * LGD (lgd_weighted_exposure), and
      # EL = EAD * LGD * PD. (Previously this column held EAD*LGD, mislabelled.)
      exposure_at_default = .data$exposure_value_usd_share,
      lgd_weighted_exposure = .data$exposure_at_default * .data$loss_given_default,
      pd_difference = .data$pd_shock - .data$pd_baseline,
      expected_loss_baseline = .data$exposure_at_default * .data$loss_given_default * .data$pd_baseline,
      expected_loss_shock = .data$exposure_at_default * .data$loss_given_default * .data$pd_shock,
      expected_loss_difference = .data$exposure_at_default * .data$loss_given_default * .data$pd_difference
    )
}


#' Aggregate simple portfolio tech details back to input-row shape
#'
#' @param portfolio_results_detailed Detailed output from \code{run_trisk_on_simple_portfolio()}
#'   before dropping \code{exposure_value_usd}.
#'
#' @return Portfolio output with one row per input portfolio row.
#' @export
aggregate_simple_portfolio_results <- function(portfolio_results_detailed) {
  portfolio_results_detailed |>
    dplyr::group_by(
      .data$.portfolio_index,
      .data$company_id,
      .data$company_name,
      .data$term,
      .data$loss_given_default
    ) |>
    dplyr::summarise(
      exposure_value_usd = dplyr::first(.data$exposure_value_usd),
      exposure_loss_shock_usd = if (all(is.na(.data$exposure_share_loss_usd))) NA_real_ else sum(.data$exposure_share_loss_usd, na.rm = TRUE),
      expected_loss_baseline = if (all(is.na(.data$expected_loss_baseline))) NA_real_ else sum(.data$expected_loss_baseline, na.rm = TRUE),
      expected_loss_shock = if (all(is.na(.data$expected_loss_shock))) NA_real_ else sum(.data$expected_loss_shock, na.rm = TRUE),
      expected_loss_difference = if (all(is.na(.data$expected_loss_difference))) NA_real_ else sum(.data$expected_loss_difference, na.rm = TRUE),
      .groups = "drop"
    ) |>
    dplyr::mutate(
      exposure_change_percent = dplyr::if_else(
        is.na(.data$exposure_value_usd) | .data$exposure_value_usd == 0,
        NA_real_,
        .data$exposure_loss_shock_usd / .data$exposure_value_usd
      )
    ) |>
    dplyr::relocate(
      "exposure_change_percent",
      .after = "exposure_loss_shock_usd"
    )
}
