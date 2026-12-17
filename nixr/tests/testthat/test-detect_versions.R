# Proposed tests for rix R/detect_versions.R.
# Replaces the top-level expect_equal() calls with test_that blocks so the
# mutation runner counts failures correctly.

testthat::test_that("detect_versions keeps all CRAN packages without @", {
  testthat::expect_equal(
    detect_versions(c("dplyr", "tidyr")),
    list(
      "cran_packages" = c("dplyr", "tidyr"),
      "archive_packages" = NULL
    )
  )
})

testthat::test_that("detect_versions splits CRAN and archive packages", {
  testthat::expect_equal(
    detect_versions(c("dplyr@0.80", "tidyr")),
    list(
      "cran_packages" = "tidyr",
      "archive_packages" = "dplyr@0.80"
    )
  )
})

testthat::test_that("detect_versions handles several archive packages", {
  testthat::expect_equal(
    detect_versions(c("dplyr@0.80", "tidyr", "ggplot2@3.4.0")),
    list(
      "cran_packages" = "tidyr",
      "archive_packages" = c("dplyr@0.80", "ggplot2@3.4.0")
    )
  )
})

testthat::test_that("detect_versions treats an empty input as CRAN branch", {
  testthat::expect_equal(
    detect_versions(character(0)),
    list(
      "cran_packages" = character(0),
      "archive_packages" = NULL
    )
  )
})
