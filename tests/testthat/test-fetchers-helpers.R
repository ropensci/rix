testthat::test_that("normalize_git_url() and parse_pkg_name_version() parse inputs", {
  testthat::expect_equal(
    normalize_git_url("ropensci/rix"),
    "https://github.com/ropensci/rix"
  )
  testthat::expect_equal(
    normalize_git_url("ropensci/rix@abc1234"),
    "https://github.com/ropensci/rix"
  )
  testthat::expect_equal(
    normalize_git_url("https://gitlab.com/user/repo@def5678"),
    "https://gitlab.com/user/repo"
  )

  testthat::expect_equal(
    parse_pkg_name_version("dplyr"),
    list(name = "dplyr", version = "latest")
  )
  testthat::expect_equal(
    parse_pkg_name_version("dplyr@1.1.4"),
    list(name = "dplyr", version = "1.1.4")
  )
})

testthat::test_that("generate_git_nix_expression() handles public and private repos", {
  pub <- generate_git_nix_expression(
    package_name = "demo",
    repo_url = "https://github.com/user/demo",
    commit = "abcdef1234567890",
    sri_hash = "sha256-deadbeef=",
    imports = "dplyr",
    remotes = list(),
    private = FALSE
  )
  testthat::expect_true(grepl("pkgs.fetchgit", pub, fixed = TRUE))
  testthat::expect_true(grepl(
    'sha256 = "sha256-deadbeef=";',
    pub,
    fixed = TRUE
  ))

  testthat::expect_error(
    generate_git_nix_expression(
      package_name = "demo",
      repo_url = "https://github.com/user/demo",
      commit = "abcdef1234567890",
      sri_hash = NULL,
      imports = "dplyr",
      remotes = list(),
      private = TRUE
    ),
    "Private repositories require SSH URLs"
  )

  testthat::expect_warning(
    priv <- generate_git_nix_expression(
      package_name = "demo",
      repo_url = "git@github.com:user/demo.git",
      commit = "abcdef1234567890",
      sri_hash = NULL,
      imports = "dplyr",
      remotes = list(),
      private = TRUE
    ),
    "configured as private and will use builtins.fetchGit"
  )
  testthat::expect_true(grepl("builtins.fetchGit", priv, fixed = TRUE))
  testthat::expect_true(grepl(
    'url = "git@github.com:user/demo.git";',
    priv,
    fixed = TRUE
  ))
  testthat::expect_false(grepl("sha256", priv, fixed = TRUE))
})

testthat::test_that("get_imports() handles R(>= ...) and packages ending in R", {
  tmpdir <- tempfile("rix-test-imports-")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  pkg_dir <- file.path(tmpdir, "samplepkg")
  dir.create(pkg_dir)
  writeLines(
    c(
      "Package: samplepkg",
      "Version: 0.1.0",
      "Depends: R(>= 3.4), myExtraR",
      "Imports: dplyr, jsonlite",
      "LinkingTo: cpp11"
    ),
    file.path(pkg_dir, "DESCRIPTION")
  )
  writeLines("# dummy NAMESPACE", file.path(pkg_dir, "NAMESPACE"))

  tarball <- file.path(tmpdir, "samplepkg_0.1.0.tar.gz")
  old_wd <- setwd(tmpdir)
  on.exit(setwd(old_wd), add = TRUE)
  utils::tar(tarball, files = "samplepkg", compression = "gzip")

  res <- get_imports(tarball)
  testthat::expect_equal(res$package, "samplepkg")
  testthat::expect_true("myExtraR" %in% res$imports)
  testthat::expect_true("dplyr" %in% res$imports)
  testthat::expect_true("jsonlite" %in% res$imports)
  testthat::expect_true("cpp11" %in% res$imports)
  testthat::expect_false("R" %in% res$imports)

  testthat::expect_error(
    get_imports(file.path(tmpdir, "not_a_tarball.txt")),
    "neither a \\.tar\\.gz archive"
  )
})

testthat::test_that("fetchlocals() validates paths and sorts multiple local tarballs", {
  testthat::expect_error(
    fetchlocals(c("does_not_exist_1.0.tar.gz")),
    "The following paths are incorrect"
  )

  tmpdir <- tempfile("rix_test_fetchlocals_")
  dir.create(tmpdir)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  make_tarball <- function(name) {
    pdir <- file.path(tmpdir, name)
    dir.create(pdir)
    writeLines(
      c(paste("Package:", name), "Version: 0.1.0"),
      file.path(pdir, "DESCRIPTION")
    )
    writeLines("# dummy", file.path(pdir, "NAMESPACE"))
    tb <- file.path(tmpdir, paste0(name, "_0.1.0.tar.gz"))
    old_wd <- setwd(tmpdir)
    on.exit(setwd(old_wd), add = TRUE)
    utils::tar(tb, files = name, compression = "gzip")
    tb
  }

  tb_b <- make_tarball("betapkg")
  tb_a <- make_tarball("alphapkg")

  out <- fetchlocals(c(tb_b, tb_a))
  pos_a <- regexpr('name = "alphapkg"', out, fixed = TRUE)
  pos_b <- regexpr('name = "betapkg"', out, fixed = TRUE)
  testthat::expect_true(pos_a > 0 && pos_b > 0 && pos_a < pos_b)
})
