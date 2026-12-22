testthat::test_that("make_nixpkgs_url() resolves dates, R versions, and branch refs offline", {
  old_cache <- getOption("rix.available_df_cache", NULL)
  on.exit(options(rix.available_df_cache = old_cache), add = TRUE)
  options(rix.available_df_cache = NULL)

  # Force offline fallback to the shipped available_df.csv
  testthat::local_mocked_bindings(
    available_df_url = function() tempfile(fileext = ".csv"),
    .package = "nixr"
  )

  by_date <- make_nixpkgs_url(date = "2026-12-07")
  testthat::expect_equal(
    by_date$url,
    "https://github.com/rstats-on-nix/nixpkgs/archive/2026-12-07.tar.gz"
  )
  testthat::expect_equal(by_date$latest_commit, "2026-12-07")
  testthat::expect_equal(by_date$r_ver, "4.6.2")
  testthat::expect_equal(
    by_date$sha256,
    "1dshp968g66wxhs9ych3hr45r4z829vq9dk6w7kld96r0gy77n9s"
  )

  by_r_ver <- make_nixpkgs_url(r_ver = "4.6.1")
  testthat::expect_equal(by_r_ver$latest_commit, "2026-10-13")
  testthat::expect_equal(by_r_ver$r_ver, "4.6.1")
  testthat::expect_true(
    is.character(by_r_ver$sha256) && nzchar(by_r_ver$sha256)
  )

  for (branch_ver in c(
    "bleeding-edge",
    "r-devel",
    "bioc-devel",
    "r-devel-bioc-devel"
  )) {
    res <- make_nixpkgs_url(r_ver = branch_ver)
    testthat::expect_true(grepl("^refs/heads/", res$latest_commit))
    testthat::expect_null(res$sha256)
  }
})
