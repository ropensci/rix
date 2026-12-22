testthat::test_that("get_git_regex() returns patterns for github, gitlab, and custom git hosts", {
  gh <- get_git_regex("github")
  testthat::expect_equal(gh$base_url, "https://github.com")
  testthat::expect_equal(gh$archive_path, "archive/")
  testthat::expect_true(grepl(
    gh$has_subdir_pattern,
    "https://github.com/user/repo/subpkg/archive/abc123.tar.gz"
  ))
  testthat::expect_false(grepl(
    gh$has_subdir_pattern,
    "https://github.com/user/repo/archive/abc123.tar.gz"
  ))

  gl <- get_git_regex("gitlab")
  testthat::expect_equal(gl$base_url, "https://gitlab.com")
  testthat::expect_equal(gl$archive_path, "-/archive/")

  custom <- get_git_regex(
    "git",
    url = "https://codeberg.org/user/repo/archive/abc123.tar.gz"
  )
  testthat::expect_equal(custom$base_url, "https://codeberg.org")

  testthat::expect_error(
    get_git_regex("git"),
    "URL parameter is required"
  )
  testthat::expect_error(
    get_git_regex("svn"),
    "Platform must be"
  )
})

testthat::test_that("nix_sri_hash() rejects empty or nonexistent paths before calling Nix", {
  testthat::expect_error(
    nix_sri_hash(character(0)),
    "must be a character scalar|does not exist"
  )
  testthat::expect_error(
    nix_sri_hash(file.path(tempdir(), "definitely_missing_dir_xyz")),
    "does not exist"
  )
})
