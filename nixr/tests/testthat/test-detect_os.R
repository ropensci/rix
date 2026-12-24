# Proposed tests for rix R/detect_os.R.

test_that("detect_os maps Windows to Linux and preserves Linux/Darwin", {
  expect_identical(
    unname(testthat::with_mocked_bindings(
      detect_os(),
      Sys.info = function() c(sysname = "Windows"),
      .package = "base"
    )),
    "Linux"
  )
  expect_identical(
    unname(testthat::with_mocked_bindings(
      detect_os(),
      Sys.info = function() c(sysname = "Linux"),
      .package = "base"
    )),
    "Linux"
  )
  expect_identical(
    unname(testthat::with_mocked_bindings(
      detect_os(),
      Sys.info = function() c(sysname = "Darwin"),
      .package = "base"
    )),
    "Darwin"
  )
})

test_that("generate_locale_archive returns exact lines and rejects other OS", {
  expected <- paste0(
    "LOCALE_ARCHIVE = if pkgs.stdenv.hostPlatform.isx86_64 && ",
    "pkgs.stdenv.hostPlatform.isLinux then ",
    '"${pkgs.glibcLocales}/lib/locale/locale-archive" else "";'
  )
  expect_identical(generate_locale_archive("Linux"), expected)
  expect_identical(generate_locale_archive("Darwin"), expected)
  expect_identical(
    tryCatch(
      generate_locale_archive("Plan9"),
      error = function(e) conditionMessage(e)
    ),
    "Operating System unsupported"
  )
})
