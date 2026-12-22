testthat::test_that("rix() validates ide, r_ver, date, and rstudio package requirements", {
  tmpdir <- tempfile("rix-test-val-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  testthat::expect_error(
    rix(date = "2026-12-07", ide = "other", project_path = tmpdir),
    "ide = 'other' has been deprecated"
  )

  testthat::expect_error(
    rix(date = "2026-12-07", ide = "notepad", project_path = tmpdir),
    "'ide' must be one of"
  )

  testthat::expect_error(
    rix(r_ver = "4.6.2", date = "2026-12-07", project_path = tmpdir),
    "Provide either an R version or a date, not both"
  )

  testthat::expect_error(
    rix(r_ver = "latest", project_path = tmpdir),
    "'latest' was deprecated"
  )

  testthat::expect_error(
    rix(date = "1999-01-01", project_path = tmpdir),
    "The provided date is not available"
  )

  testthat::expect_error(
    rix(date = "2026-12-07", ide = "rstudio", project_path = tmpdir),
    "You chose 'rstudio' as the IDE, but didn't add any R packages"
  )
})

testthat::test_that("rix() respects overwrite = FALSE when default.nix already exists", {
  tmpdir <- tempfile("rix-test-overwrite-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  sentinel <- "# keep me"
  writeLines(sentinel, file.path(tmpdir, "default.nix"))

  testthat::expect_error(
    rix(
      date = "2026-12-07",
      r_pkgs = "dplyr",
      ide = "none",
      project_path = tmpdir,
      overwrite = FALSE,
      message_type = "quiet"
    ),
    "exists in.*overwrite == TRUE"
  )
  testthat::expect_equal(readLines(file.path(tmpdir, "default.nix")), sentinel)
})

testthat::test_that("generate_locale_variables() handles custom options and invalid keys", {
  old_opt <- getOption("rix.nix_locale_variables", NULL)
  on.exit(options(rix.nix_locale_variables = old_opt), add = TRUE)

  options(
    rix.nix_locale_variables = list(
      LANG = "fr_FR.UTF-8",
      LC_ALL = "fr_FR.UTF-8"
    )
  )
  res <- generate_locale_variables()
  testthat::expect_true(grepl('LANG = "fr_FR.UTF-8";', res, fixed = TRUE))
  testthat::expect_true(grepl('LC_ALL = "fr_FR.UTF-8";', res, fixed = TRUE))
  testthat::expect_false(grepl("LC_TIME", res, fixed = TRUE))

  options(rix.nix_locale_variables = list(INVALID_LOCALE = "C"))
  testthat::expect_error(
    generate_locale_variables(),
    "only allows the following element names"
  )
})
