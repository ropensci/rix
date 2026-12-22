testthat::test_that("remove_r_libs_user() matches regex metacharacters literally", {
  old_libpaths <- .libPaths()
  old_r_libs_user <- Sys.getenv("R_LIBS_USER", unset = NA_character_)
  on.exit(
    {
      .libPaths(old_libpaths)
      if (is.na(old_r_libs_user)) {
        Sys.unsetenv("R_LIBS_USER")
      } else {
        Sys.setenv(R_LIBS_USER = old_r_libs_user)
      }
    },
    add = TRUE
  )

  user_lib <- file.path(tempdir(), "lib[1]+(a).$")
  other_lib <- file.path(tempdir(), "lib1a")
  dir.create(user_lib, showWarnings = FALSE, recursive = TRUE)
  dir.create(other_lib, showWarnings = FALSE, recursive = TRUE)
  user_lib <- normalizePath(user_lib)
  other_lib <- normalizePath(other_lib)

  .libPaths(c(user_lib, other_lib))
  Sys.setenv(R_LIBS_USER = user_lib)
  remove_r_libs_user()

  testthat::expect_false(user_lib %in% .libPaths())
  testthat::expect_true(other_lib %in% .libPaths())
})

testthat::test_that("remove_r_libs_user() handles absent and empty R_LIBS_USER", {
  old_libpaths <- .libPaths()
  old_r_libs_user <- Sys.getenv("R_LIBS_USER", unset = NA_character_)
  on.exit(
    {
      .libPaths(old_libpaths)
      if (is.na(old_r_libs_user)) {
        Sys.unsetenv("R_LIBS_USER")
      } else {
        Sys.setenv(R_LIBS_USER = old_r_libs_user)
      }
    },
    add = TRUE
  )

  first_lib <- file.path(tempdir(), "first-lib")
  second_lib <- file.path(tempdir(), "second-lib")
  dir.create(first_lib, showWarnings = FALSE, recursive = TRUE)
  dir.create(second_lib, showWarnings = FALSE, recursive = TRUE)
  first_lib <- normalizePath(first_lib)
  second_lib <- normalizePath(second_lib)

  for (r_libs_user in list(NA_character_, "")) {
    .libPaths(c(first_lib, second_lib))
    if (is.na(r_libs_user)) {
      Sys.unsetenv("R_LIBS_USER")
    } else {
      Sys.setenv(R_LIBS_USER = r_libs_user)
    }
    remove_r_libs_user()

    testthat::expect_true(first_lib %in% .libPaths())
    testthat::expect_true(second_lib %in% .libPaths())
  }
})

testthat::test_that("remove_r_libs_user() removes all multi-path entries", {
  old_libpaths <- .libPaths()
  old_r_libs_user <- Sys.getenv("R_LIBS_USER", unset = NA_character_)
  on.exit(
    {
      .libPaths(old_libpaths)
      if (is.na(old_r_libs_user)) {
        Sys.unsetenv("R_LIBS_USER")
      } else {
        Sys.setenv(R_LIBS_USER = old_r_libs_user)
      }
    },
    add = TRUE
  )

  user_lib_one <- file.path(tempdir(), "user-lib-one")
  user_lib_two <- file.path(tempdir(), "user-lib-two")
  other_lib <- file.path(tempdir(), "other-lib")
  dir.create(user_lib_one, showWarnings = FALSE, recursive = TRUE)
  dir.create(user_lib_two, showWarnings = FALSE, recursive = TRUE)
  dir.create(other_lib, showWarnings = FALSE, recursive = TRUE)
  user_lib_one <- normalizePath(user_lib_one)
  user_lib_two <- normalizePath(user_lib_two)
  other_lib <- normalizePath(other_lib)

  .libPaths(c(user_lib_one, other_lib, user_lib_two))
  Sys.setenv(
    R_LIBS_USER = paste(
      c("", user_lib_one, user_lib_two, ""),
      collapse = .Platform$path.sep
    )
  )
  remove_r_libs_user()

  testthat::expect_false(user_lib_one %in% .libPaths())
  testthat::expect_false(user_lib_two %in% .libPaths())
  testthat::expect_true(other_lib %in% .libPaths())
})

testthat::test_that("poll_sys_proc_blocking() reports non-zero exit status", {
  old_testthat <- Sys.getenv("TESTTHAT", unset = NA_character_)
  on.exit(
    {
      if (is.na(old_testthat)) {
        Sys.unsetenv("TESTTHAT")
      } else {
        Sys.setenv(TESTTHAT = old_testthat)
      }
    },
    add = TRUE
  )
  Sys.setenv(TESTTHAT = "false")

  output <- testthat::capture_output(
    poll_sys_proc_blocking(
      cmd = "nix-build",
      proc = list(status = 100L, stdout = raw(0)),
      what = "nix-build",
      message_type = "simple"
    )
  )

  testthat::expect_match(
    paste(output, collapse = "\n"),
    "failed with generic build failure \\(100\\)\\."
  )
})

testthat::test_that("poll_sys_proc_blocking() stays quiet for quiet failures", {
  old_testthat <- Sys.getenv("TESTTHAT", unset = NA_character_)
  on.exit(
    {
      if (is.na(old_testthat)) {
        Sys.unsetenv("TESTTHAT")
      } else {
        Sys.setenv(TESTTHAT = old_testthat)
      }
    },
    add = TRUE
  )
  Sys.setenv(TESTTHAT = "false")

  output <- testthat::capture_output(
    poll_sys_proc_blocking(
      cmd = "nix-build",
      proc = list(status = 100L, stdout = raw(0)),
      what = "nix-build",
      message_type = "quiet"
    )
  )

  testthat::expect_identical(output, "")
})
