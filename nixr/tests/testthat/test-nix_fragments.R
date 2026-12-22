testthat::test_that("generate_rpkgs() renders package list or NULL", {
  testthat::expect_null(generate_rpkgs("", ""))
  testthat::expect_identical(
    generate_rpkgs("\n      dplyr\n      tidyr", "rpkgs"),
    paste0(
      "\n  rpkgs = builtins.attrValues {\n",
      "    inherit (pkgs.rPackages) \n      dplyr\n      tidyr;\n  };\n"
    )
  )
})

testthat::test_that("generate_tex_pkgs() prepends scheme-small", {
  testthat::expect_null(generate_tex_pkgs(NULL))
  testthat::expect_identical(
    generate_tex_pkgs(c("amsmath")),
    paste0(
      "\n  tex = (pkgs.texliveSmall.withPackages (ps: with ps; [\n",
      "      amsmath\n  ]));\n"
    )
  )
})

testthat::test_that("generate_inherit() is stable for rixpress compatibility", {
  testthat::expect_identical(
    generate_inherit(),
    "\nin\n  {\n    inherit pkgs shell;\n  }"
  )
})

testthat::test_that("remove_empty_lines() collapses repeated blank lines", {
  testthat::expect_identical(
    remove_empty_lines(c("a", "", "", "b", "", "c")),
    c("a", "", "b", "", "c")
  )
})

testthat::test_that("generate_set_reticulate() emits env var only with Python", {
  testthat::expect_identical(generate_set_reticulate(NULL, ""), "")
  testthat::expect_identical(
    generate_set_reticulate(list(py_version = "3.12"), "pyconf"),
    'RETICULATE_PYTHON = "${pkgs.python312}/bin/python";\n'
  )
})

testthat::test_that("generate_locale_variables() validates option names", {
  old <- options(rix.nix_locale_variables = list(LANG = "C.UTF-8"))
  on.exit(options(old), add = TRUE)
  testthat::expect_identical(
    generate_locale_variables(),
    'LANG = "C.UTF-8";'
  )
  options(rix.nix_locale_variables = list(BAD = "C"))
  testthat::expect_error(generate_locale_variables(), "only allows")
})
