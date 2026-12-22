testthat::test_that("rix() with ide = 'arf' and r_pkgs generates arfWrapper", {
  tmpdir <- tempfile("rix-test-arf-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  rix(
    date = "2026-12-07",
    r_pkgs = c("dplyr"),
    ide = "arf",
    project_path = tmpdir,
    overwrite = TRUE,
    message_type = "quiet"
  )

  nix_lines <- readLines(file.path(tmpdir, "default.nix"))
  wrapped_start <- grep(
    "wrapped_pkgs = pkgs\\.arfWrapper\\.override",
    nix_lines
  )
  testthat::expect_length(wrapped_start, 1L)
  testthat::expect_equal(
    nix_lines[wrapped_start:(wrapped_start + 2L)],
    c(
      "  wrapped_pkgs = pkgs.arfWrapper.override {",
      "    packages = pkgs.lib.flatten [  rpkgs  ];",
      "  };"
    )
  )
  testthat::expect_true(any(grepl("wrapped_pkgs", nix_lines, fixed = TRUE)))
})

testthat::test_that("rix() with ide = 'arf' without r_pkgs still includes arfWrapper", {
  tmpdir <- tempfile("rix-test-arf-nopkgs-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  rix(
    date = "2026-12-07",
    ide = "arf",
    project_path = tmpdir,
    overwrite = TRUE,
    message_type = "quiet"
  )

  nix_lines <- readLines(file.path(tmpdir, "default.nix"))
  testthat::expect_true(any(grepl("pkgs\\.arfWrapper\\.override", nix_lines)))
  testthat::expect_true(any(grepl(
    "buildInputs = pkgs\\.lib\\.flatten \\[.*wrapped_pkgs",
    nix_lines
  )))
})

testthat::test_that("rix() with ide = 'arf' and py_conf does not inject radian override", {
  tmpdir <- tempfile("rix-test-arf-py-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  rix(
    date = "2026-12-07",
    r_pkgs = c("reticulate"),
    py_conf = list(
      py_version = "3.13",
      py_pkgs = c("numpy")
    ),
    ide = "arf",
    project_path = tmpdir,
    overwrite = TRUE,
    message_type = "quiet"
  )

  nix_lines <- readLines(file.path(tmpdir, "default.nix"))
  testthat::expect_true(any(grepl("pkgs\\.arfWrapper\\.override", nix_lines)))
  testthat::expect_false(any(grepl("radian =", nix_lines, fixed = TRUE)))
})

testthat::test_that("rix() with ide = 'arf' warns for dates or R versions before 2026-10-13", {
  tmpdir <- tempfile("rix-test-arf-warn-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  testthat::expect_warning(
    rix(
      date = "2026-10-05",
      r_pkgs = c("dplyr"),
      ide = "arf",
      project_path = tmpdir,
      overwrite = TRUE,
      message_type = "quiet"
    ),
    "'arf' is only available from 2026-10-13"
  )

  testthat::expect_warning(
    rix(
      r_ver = "4.6.0",
      r_pkgs = c("dplyr"),
      ide = "arf",
      project_path = tmpdir,
      overwrite = TRUE,
      message_type = "quiet"
    ),
    "'arf' is only available from 2026-10-13"
  )
})
