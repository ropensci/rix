testthat::test_that("Test that generate_locale_archive fails", {
  testthat::expect_error(
    generate_locale_archive("Plan9"),
    "Operating System unsupported"
  )
})

testthat::test_that("generate_locale_archive uses stdenv.hostPlatform.isLinux", {
  res <- generate_locale_archive("Linux")
  testthat::expect_true(grepl(
    "pkgs\\.stdenv\\.hostPlatform\\.isx86_64 && pkgs\\.stdenv\\.hostPlatform\\.isLinux",
    res
  ))
})
