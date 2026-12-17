synthetic_renv_lock_example <- list(
  R = list(Version = "4.4.1"),
  Packages = list(
    MASS = list(
      Package = "MASS",
      Version = "7.3-56",
      Source = "Repository",
      Repository = "CRAN",
      Hash = "af0e1955cb80bb36b7988cc657db261e",
      Requirements = c()
    ),
    githubpkg = list(
      Package = "githubpkg",
      Source = "GitHub",
      RemoteType = "github",
      RemoteUser = "user",
      RemoteRepo = "repo",
      RemoteSha = "yki8snny7wgpjolz5cq0bwxjshxdd0xv0mcyygoz",
      RemoteHost = "api.github.com"
    ),
    gitlabpkg = list(
      Package = "gitlabpkg",
      Source = "GitLab",
      RemoteType = "gitlab",
      RemoteUser = "user",
      RemoteRepo = "repo",
      RemoteSha = "45p9megdp0i5230rtw1lisy6rquc466zb9yxn7eh",
      RemoteHost = "gitlab.com"
    ),
    unsupported = list(
      Package = "unsupported",
      Source = "unsupported",
      RemoteType = "unsupported",
      RemoteUser = "user",
      RemoteRepo = "repo",
      RemoteSha = "i52gyxn30rtw1l45p9me7ehdp0rquc466isy6zb9",
      RemoteHost = "unsupported.com"
    )
  )
)

expected_git_pkg <- list(
  githubpkg = list(
    package_name = "githubpkg",
    repo_url = "https://github.com/user/repo",
    commit = "yki8snny7wgpjolz5cq0bwxjshxdd0xv0mcyygoz"
  ),
  gitlabpkg = list(
    package_name = "gitlabpkg",
    repo_url = "https://gitlab.com/user/repo",
    commit = "45p9megdp0i5230rtw1lisy6rquc466zb9yxn7eh"
  )
)

testthat::test_that("read_renv_lock() validates existence and JSON", {
  testthat::expect_error(
    read_renv_lock("nosuchfile"),
    "nosuchfile does not exist"
  )
  tmpf <- tempfile()
  on.exit(unlink(tmpf), add = TRUE)
  cat("not json", file = tmpf)
  testthat::expect_error(
    read_renv_lock(tmpf),
    "Error reading renv\\.lock file"
  )
})

testthat::test_that("renv_remote_pkgs() extracts supported remotes", {
  testthat::expect_equal(
    renv_remote_pkgs(synthetic_renv_lock_example$Packages[c(
      "githubpkg",
      "gitlabpkg"
    )]),
    expected_git_pkg
  )
  testthat::expect_error(
    renv_remote_pkgs(synthetic_renv_lock_example$Packages),
    "Not a package installed from a remote outside of the main package repositories"
  )
  testthat::expect_error(
    renv_remote_pkgs(
      synthetic_renv_lock_example$Packages[
        c("githubpkg", "gitlabpkg", "unsupported")
      ],
      host = "unsupported"
    ),
    "Unsupported remote host:"
  )
  testthat::expect_error(
    renv_remote_pkgs(synthetic_renv_lock_example$Packages[
      c("githubpkg", "gitlabpkg", "unsupported")
    ]),
    "has unsupported remote host"
  )
  testthat::expect_error(
    renv_remote_pkgs(
      synthetic_renv_lock_example$Packages[
        c("githubpkg", "gitlabpkg", "unsupported")
      ],
      host = "api.github.com"
    ),
    "does not match the provided host"
  )
})

testthat::test_that("renv_lock_r_ver() reads and overrides R version", {
  tmpf <- tempfile()
  on.exit(unlink(tmpf), add = TRUE)
  jsonlite::write_json(
    list(R = list(Version = "4.4.1")),
    tmpf,
    auto_unbox = TRUE
  )
  renv_lock <- read_renv_lock(tmpf)
  testthat::expect_equal(renv_lock_r_ver(renv_lock), "4.4.1")
  testthat::expect_equal(renv_lock_r_ver(renv_lock, "4.3.3"), "4.3.3")
})
