testthat::test_that("is_nixos() detects NixOS markers", {
  res <- testthat::with_mocked_bindings(
    is_nixos(),
    file.exists = function(...) FALSE,
    readLines = function(...) character(),
    .package = "base"
  )
  testthat::expect_false(res)

  res <- testthat::with_mocked_bindings(
    is_nixos(),
    file.exists = function(path, ...) identical(path, "/etc/NIXOS"),
    .package = "base"
  )
  testthat::expect_true(res)

  res <- testthat::with_mocked_bindings(
    is_nixos(),
    file.exists = function(path, ...) identical(path, "/etc/os-release"),
    readLines = function(...) "ID=nixos",
    .package = "base"
  )
  testthat::expect_true(res)
})

testthat::test_that("setup_cachix() validates nix_conf_path", {
  testthat::expect_error(
    setup_cachix(character()),
    "nix_conf_path.*must be a character scalar"
  )
  testthat::expect_error(
    setup_cachix(c("a", "b")),
    "nix_conf_path.*must be a character scalar"
  )
  testthat::with_mocked_bindings(
    testthat::expect_error(
      setup_cachix(1),
      "nix_conf_path.*must be a character scalar"
    ),
    nix_build_installed = function() FALSE
  )
})
