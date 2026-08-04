# trisk_coverage_report() — PRE-RUN coverage contract.
# Pins: character-coerced company_id matching on every side, per-obligor loan
# aggregation, in_financials = NA (unchecked) vs FALSE (missing), runnable
# semantics, exposure_coverage_share fingerprint, and the loud warning naming
# excluded company_id(s).

make_coverage_portfolio <- function() {
  tibble::tibble(
    company_id         = c("A", "A", "B", "C"),
    company_name       = c("Alpha", "Alpha", "Beta", "Gamma"),
    term               = c(1L, 2L, 1L, 1L),
    exposure_value_usd = c(100, 200, 300, 400)
  )
}

test_that("full coverage: share == 1 and no warning", {
  portfolio  <- make_coverage_portfolio()
  assets     <- tibble::tibble(company_id = c("A", "B", "C"))
  financials <- tibble::tibble(company_id = c("A", "B", "C"))

  expect_no_warning(
    report <- trisk_coverage_report(portfolio, assets, financials)
  )

  expect_identical(report$summary$exposure_coverage_share, 1)
  expect_identical(report$summary$n_obligors_runnable, 3L)
  expect_true(all(report$by_company$runnable))
})

test_that("partial coverage: exact share fingerprint and warning names the missing obligor", {
  portfolio  <- make_coverage_portfolio()
  # C (exposure 400 of 1000 total) is absent from assets -> not runnable.
  assets     <- tibble::tibble(company_id = c("A", "B"))
  financials <- tibble::tibble(company_id = c("A", "B"))

  expect_warning(
    report <- trisk_coverage_report(portfolio, assets, financials),
    "C"
  )

  # Fingerprint: runnable exposure = 100 + 200 + 300 = 600 of 1000 total.
  expect_identical(report$summary$exposure_total_usd, 1000)
  expect_identical(report$summary$exposure_runnable_usd, 600)
  expect_identical(report$summary$exposure_coverage_share, 0.6)
  expect_identical(report$summary$n_obligors_runnable, 2L)

  row_c <- report$by_company[report$by_company$company_id == "C", ]
  expect_false(row_c$in_assets)
  expect_false(row_c$runnable)
})

test_that("financial_data = NULL: in_financials is NA and runnable is assets-driven", {
  portfolio <- make_coverage_portfolio()
  assets    <- tibble::tibble(company_id = c("A", "B"))

  expect_warning(
    report <- trisk_coverage_report(portfolio, assets),
    "C"
  )

  expect_true(all(is.na(report$by_company$in_financials)))
  expect_identical(report$summary$n_obligors_in_financials, NA_integer_)

  # NA financials check must not veto runnability: A and B run, C does not.
  expect_identical(
    report$by_company$runnable[order(report$by_company$company_id)],
    c(TRUE, TRUE, FALSE)
  )
  expect_identical(report$summary$n_obligors_runnable, 2L)
})

test_that("obligor in assets but missing from financials is NOT runnable", {
  portfolio  <- make_coverage_portfolio()
  assets     <- tibble::tibble(company_id = c("A", "B", "C"))
  # B has assets but no financial features -> TRISK cannot run it.
  financials <- tibble::tibble(company_id = c("A", "C"))

  expect_warning(
    report <- trisk_coverage_report(portfolio, assets, financials),
    "B"
  )

  row_b <- report$by_company[report$by_company$company_id == "B", ]
  expect_true(row_b$in_assets)
  expect_false(row_b$in_financials)
  expect_false(row_b$runnable)

  # Fingerprint: 100 + 200 + 400 = 700 runnable of 1000.
  expect_identical(report$summary$exposure_coverage_share, 0.7)
})

test_that("multi-loan obligor aggregates to one row (n_loans + summed exposure)", {
  portfolio  <- make_coverage_portfolio()
  assets     <- tibble::tibble(company_id = c("A", "B", "C"))
  financials <- tibble::tibble(company_id = c("A", "B", "C"))

  report <- trisk_coverage_report(portfolio, assets, financials)

  expect_identical(nrow(report$by_company), 3L)
  row_a <- report$by_company[report$by_company$company_id == "A", ]
  expect_identical(row_a$n_loans, 2L)
  expect_identical(row_a$exposure_value_usd, 300)
  expect_identical(row_a$company_name, "Alpha")

  expect_identical(report$summary$n_loans, 4L)
  expect_identical(report$summary$n_obligors, 3L)
})

test_that("missing required columns fail fast with informative errors", {
  portfolio <- make_coverage_portfolio()
  assets    <- tibble::tibble(company_id = c("A", "B", "C"))

  expect_error(
    trisk_coverage_report(dplyr::select(portfolio, -"exposure_value_usd"), assets),
    "exposure_value_usd"
  )
  expect_error(
    trisk_coverage_report(dplyr::select(portfolio, -"company_id"), assets),
    "company_id"
  )
  expect_error(
    trisk_coverage_report(portfolio, tibble::tibble(x = 1)),
    "assets_data"
  )
  expect_error(
    trisk_coverage_report(portfolio, assets,
                          financial_data = tibble::tibble(x = 1)),
    "financial_data"
  )
})

test_that("empty portfolio stops with a clear message", {
  empty  <- tibble::tibble(company_id = character(), exposure_value_usd = numeric())
  assets <- tibble::tibble(company_id = "A")

  expect_error(trisk_coverage_report(empty, assets), "zero rows")
})

test_that("integer/character company_id mismatch across inputs still matches", {
  portfolio  <- tibble::tibble(
    company_id         = c(1L, 2L),
    exposure_value_usd = c(100, 200)
  )
  assets     <- tibble::tibble(company_id = c("1", "2"))
  financials <- tibble::tibble(company_id = c(1, 2)) # doubles, another mismatch

  expect_no_warning(
    report <- trisk_coverage_report(portfolio, assets, financials)
  )

  expect_identical(report$by_company$company_id, c("1", "2"))
  expect_true(all(report$by_company$in_assets))
  expect_true(all(report$by_company$in_financials))
  expect_identical(report$summary$exposure_coverage_share, 1)
})

test_that("company_name absent from portfolio is NA-filled, not an error", {
  portfolio <- tibble::tibble(
    company_id         = c("A", "B"),
    exposure_value_usd = c(100, 200)
  )
  assets    <- tibble::tibble(company_id = c("A", "B"))

  report <- trisk_coverage_report(portfolio, assets)

  expect_identical(report$by_company$company_name,
                   c(NA_character_, NA_character_))
})
