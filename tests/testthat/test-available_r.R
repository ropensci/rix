testthat::test_that("available_r lists channels and all available R versions", {
  testthat::skip_on_cran()
  available_df <- available_df()
  testthat::expect_equal(
    available_r(),
    c(
      "bleeding-edge",
      "frozen-edge",
      "r-devel",
      "bioc-devel",
      "r-devel-bioc-devel",
      "latest-upstream",
      unique(available_df$`R.version`)
    )
  )
})

testthat::test_that("available_df() caches results across calls", {
  testthat::skip_on_cran()

  old_cache <- getOption("rix.available_df_cache", NULL)
  on.exit(options(rix.available_df_cache = old_cache), add = TRUE)
  options(rix.available_df_cache = NULL)

  result_first <- available_df()
  result_second <- available_df()

  testthat::expect_true(!is.null(result_second))
  testthat::expect_s3_class(result_second, "data.frame")
  testthat::expect_equal(result_first, result_second)
})

testthat::test_that("available_df() prefers the list on GitHub over the shipped copy", {
  old_cache <- getOption("rix.available_df_cache", NULL)
  on.exit(options(rix.available_df_cache = old_cache), add = TRUE)
  options(rix.available_df_cache = NULL)

  shipped <- utils::read.csv(
    system.file("extdata", "available_df.csv", package = "nixr")
  )
  newer <- shipped[nrow(shipped), ]
  newer$date <- "2999-01-01"
  remote <- tempfile(fileext = ".csv")
  utils::write.csv(rbind(shipped, newer), remote, row.names = FALSE)
  testthat::local_mocked_bindings(
    available_df_url = function() remote,
    .package = "nixr"
  )

  testthat::expect_true("2999-01-01" %in% available_dates())
})

testthat::test_that("available_df() falls back to the shipped copy when offline", {
  old_cache <- getOption("rix.available_df_cache", NULL)
  on.exit(options(rix.available_df_cache = old_cache), add = TRUE)
  options(rix.available_df_cache = NULL)

  testthat::local_mocked_bindings(
    available_df_url = function() tempfile(fileext = ".csv"),
    .package = "nixr"
  )

  testthat::expect_equal(
    available_df(),
    utils::read.csv(system.file(
      "extdata",
      "available_df.csv",
      package = "nixr"
    ))
  )
})
