# Regression for the "net-zero results identical across technologies" bug.
#
# Symptom (reported by a bank analyst): for a debtor with several
# (sector, technology) rows under the same term, every technology returned the
# SAME expected loss, so there was "no movement across technologies".
#
# Root cause: run_trisk_on_simple_portfolio was designed for a company-level
# portfolio WITHOUT sector/technology. When fed a technology-resolved (row-level)
# portfolio that DOES carry sector/technology, join_simple_portfolio_to_trisk()
# joined only on (company_id, term); the portfolio's sector/technology collided
# with trisk_agg's and dplyr renamed them sector.x/sector.y/technology.x/.y.
# add_exposure_share_from_npv() then referenced the bare sector/technology names,
# which no longer existed, silently dropped them from the grouping keys, never
# split exposure by technology, and (because PD is sector-level) collapsed EL to
# one identical value per debtor/sector.
#
# The fix: the join keys also include sector/technology when present, and the
# exposure share is allocated across a debtor's technologies by baseline-NPV
# share. EL then varies by technology and the per-debtor exposure still totals
# the original loan amount (no double counting from the duplicated input rows).

# --- AA11-shaped fixtures (numbers taken from the analyst's saved model run) ---

aa11_npv_results <- function() {
  tibble::tibble(
    run_id = "run1",
    asset_id = c("a1", "a2"),
    company_id = "AA11",
    country_iso2 = "ID",
    sector = "Oil&Gas",
    technology = c("Gas", "Oil"),
    net_present_value_baseline = c(13655834812, 13918383497),
    net_present_value_shock    = c(7079938096, 8099985527)   # delayed-transition shock
  )
}

aa11_pd_results <- function() {
  # PD is resolved at sector/term level (no technology dimension), exactly as
  # trisk.model emits it. term 5 is the one the AA11 loans use.
  tibble::tibble(
    run_id = "run1",
    company_id = "AA11",
    sector = "Oil&Gas",
    technology = "Gas",
    term = 1:5,
    pd_baseline = c(0.0009419904, 0.0164762240, 0.0456812047, 0.0783698268, 0.1101895572),
    pd_shock    = c(0.01499104, 0.07082536, 0.12570635, 0.17173856, 0.21006130)
  )
}

aa11_row_level_portfolio <- function() {
  # Technology-resolved portfolio: the company's exposure is repeated on each
  # technology row (a common export shape). Both rows carry the FULL company
  # exposure; the analysis must split it by NPV share, not double-count it.
  tibble::tibble(
    company_id = "AA11",
    company_name = "aaaaa",
    sector = "Oil&Gas",
    technology = c("Gas", "Oil"),
    country_iso2 = "ID",
    exposure_value_usd = c(1136613.17, 1136613.17),
    term = 5,
    loss_given_default = 0.375898,
    .portfolio_index = 1:2
  )
}

test_that("RL1: technology-resolved join keeps sector/technology (no .x/.y collision)", {
  trisk_agg <- aggregate_trisk_outputs_simple(aa11_npv_results(), aa11_pd_results())
  joined <- join_simple_portfolio_to_trisk(aa11_row_level_portfolio(), trisk_agg)

  # The bug signature was sector.x/sector.y after the join. The fix joins ON
  # sector/technology so they survive as single, un-suffixed columns.
  expect_false(any(grepl("\\.(x|y)$", colnames(joined))))
  expect_true(all(c("sector", "technology") %in% colnames(joined)))

  # Each portfolio row matches exactly its own technology (no cross fan-out):
  gas <- joined[joined$technology == "Gas" & joined$term == 5, ]
  oil <- joined[joined$technology == "Oil" & joined$term == 5, ]
  expect_equal(nrow(gas), 1L)
  expect_equal(nrow(oil), 1L)
  expect_equal(gas$net_present_value_baseline, 13655834812)
  expect_equal(oil$net_present_value_baseline, 13918383497)
})

test_that("RL2: exposure splits by NPV share and totals the original loan", {
  trisk_agg <- aggregate_trisk_outputs_simple(aa11_npv_results(), aa11_pd_results())
  joined <- join_simple_portfolio_to_trisk(aa11_row_level_portfolio(), trisk_agg)
  shared <- add_exposure_share_from_npv_row_level(joined)

  gas <- shared$exposure_value_usd_share[shared$technology == "Gas"]
  oil <- shared$exposure_value_usd_share[shared$technology == "Oil"]

  # Split by baseline-NPV share, NOT equal, NOT the full (doubled) exposure.
  expect_false(isTRUE(all.equal(gas, oil)))
  expect_equal(gas + oil, 1136613.17, tolerance = 1e-4)   # de-duplicated total
  expect_equal(gas, 562895.4, tolerance = 1e-1)
  expect_equal(oil, 573717.7, tolerance = 1e-1)
})

test_that("RL3: expected loss now MOVES across technologies for the same debtor", {
  trisk_agg <- aggregate_trisk_outputs_simple(aa11_npv_results(), aa11_pd_results())
  joined <- join_simple_portfolio_to_trisk(aa11_row_level_portfolio(), trisk_agg)
  shared <- add_exposure_share_from_npv_row_level(joined)
  metrics <- compute_simple_portfolio_metrics(shared)

  gas <- metrics[metrics$technology == "Gas", ]
  oil <- metrics[metrics$technology == "Oil", ]

  # The reported bug: these were identical. They must now differ.
  expect_false(isTRUE(all.equal(gas$expected_loss_baseline, oil$expected_loss_baseline)))
  expect_false(isTRUE(all.equal(gas$expected_loss_shock, oil$expected_loss_shock)))

  # Lock the analyst-validated magnitudes (positive-EL package convention).
  expect_equal(abs(gas$expected_loss_baseline), 23315.15, tolerance = 1e-2)
  expect_equal(abs(oil$expected_loss_baseline), 23763.41, tolerance = 1e-2)
  expect_equal(abs(gas$expected_loss_shock), 44447.14, tolerance = 1e-2)
  expect_equal(abs(oil$expected_loss_shock), 45301.68, tolerance = 1e-2)

  # Basel identity still holds row-by-row: EL = EAD * LGD * PD.
  expect_equal(
    metrics$expected_loss_baseline,
    metrics$exposure_at_default * metrics$loss_given_default * metrics$pd_baseline
  )
})

test_that("RL4: company-level (no sector/technology) portfolio is UNCHANGED by the fix", {
  # Backward-compatibility guard: a true simple portfolio has no sector/technology,
  # so the join must still key only on (company_id, term) and fan out across the
  # company's technologies exactly as before.
  trisk_agg <- aggregate_trisk_outputs_simple(aa11_npv_results(), aa11_pd_results())
  simple_port <- tibble::tibble(
    company_id = "AA11", company_name = "aaaaa",
    exposure_value_usd = 1136613.17, term = 5, loss_given_default = 0.375898,
    .portfolio_index = 1L
  )
  joined <- join_simple_portfolio_to_trisk(simple_port, trisk_agg)
  # One loan fans out to both technologies (Gas, Oil) at term 5.
  expect_equal(sum(joined$term == 5), 2L)
  expect_true(all(c("sector", "technology") %in% colnames(joined)))

  shared <- add_exposure_share_from_npv(joined)        # existing simple path
  metrics <- compute_simple_portfolio_metrics(shared)
  t5 <- metrics[metrics$term == 5, ]
  # Exposure still reconciles to the single loan, split across technologies.
  expect_equal(sum(t5$exposure_value_usd_share), 1136613.17, tolerance = 1e-4)
})
