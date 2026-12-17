testthat::test_that("rprofile text matches the rix golden .Rprofile body", {
  expected <- readLines(testthat::test_path("testdata", "golden_Rprofile.txt"))
  rprofile_deparsed <- deparse_chr1(
    expr = nix_rprofile(),
    collapse = "\n"
  )
  actual <- strsplit(
    paste(get_rprofile_text(rprofile_deparsed), collapse = "\n"),
    "\n",
    fixed = TRUE
  )[[1]]
  testthat::expect_identical(actual, expected)
})

testthat::test_that("is_nix_r_session() follows NIX_STORE", {
  old <- Sys.getenv("NIX_STORE", unset = NA)
  on.exit(
    if (is.na(old)) Sys.unsetenv("NIX_STORE") else Sys.setenv(NIX_STORE = old),
    add = TRUE
  )
  Sys.setenv(NIX_STORE = "")
  testthat::expect_false(is_nix_r_session())
  Sys.setenv(NIX_STORE = "/nix/store")
  testthat::expect_true(is_nix_r_session())
})
