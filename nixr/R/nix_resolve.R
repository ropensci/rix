#' Return Data Frame with R, Bioc Versions and Supported Platforms
#' @return A data frame with columns:
#' - `year`: character
#' - `R.version`: character; e.g., `"3.5.3"``
#' - `bioc_version`: character; Bioconducotr version, e.g., `"3.22"`
#' - `date`: character; in format `<yyyy>-<mm>-<dd>`
#' - `Linux/wsl`: character; `"supported"`, `"unsupported"`, or `"might work"``
#' - `Apple Silicon`: character; `"supported"`, `"unsupported"`, `"might work"`,
#'   or `"supported (Rstudio broken)"`
#' - `Intel Mac`: character; `"supported"`, `"unsupported"`, or `"might work"``
#' @family available versions
#' @export
#' @importFrom utils read.csv
#'
#' @examples
#' available_dates()
available_df <- function() {
  cached <- getOption("rix.available_df_cache")
  if (!is.null(cached)) {
    return(cached)
  }

  # Prefer the list on GitHub: it gains a date every week, while the copy
  # shipped with the package stops at its release
  result <- tryCatch(
    suppressWarnings(read.csv(available_df_url())),
    error = function(e) {
      # Fall back to the shipped copy when offline
      local_path <- system.file("extdata", "available_df.csv", package = "nixr")
      if (!nzchar(local_path)) {
        stop(
          "Could not fetch available_df.csv from the rOpenSci GitHub ",
          "repository, and no local copy was found.\n",
          "Please check your internet connection and try again."
        )
      }
      read.csv(local_path)
    }
  )
  options(rix.available_df_cache = result)
  result
}

#' URL of the Up-to-Date List of Available Dates
#' @return A character string.
#' @export
available_df_url <- function() {
  # nolint start: line_length_linter
  "https://raw.githubusercontent.com/ropensci/rix/refs/heads/main/inst/extdata/available_df.csv"
  # nolint end
}

#' List Available R Versions from the rstats-on-nix Fork of Nixpkgs
#' @return A character vector containing the available R versions.
#' @family available versions
#' @export
#'
#' @examples
#' available_r()
available_r <- function() {
  r_versions <- unique(available_df()$`R.version`)
  c(
    "bleeding-edge",
    "frozen-edge",
    "r-devel",
    "bioc-devel",
    "r-devel-bioc-devel",
    "latest-upstream",
    r_versions
  )
}

#' List Available Dates for R and Bioconductor Releases
#' @return A character vector containing the available dates
#' @family available versions
#' @export
#'
#' @examples
#' available_dates()
available_dates <- function() {
  unique(available_df()$date)
}

#' Get Latest R Version for Given Date
#' @param date Character, one of the available dates.
#' @return A character vector showing the version for a given date
#' @export
#'
get_version_from_date <- function(date) {
  stopifnot(
    "`date` must be a character scalar." = is.character(date) &&
      length(date) == 1L
  )
  available_df <- available_df()
  available_df$`R.version`[available_df$date == date]
}

#' Get Latest Most Recent Date for Given R Version
#' @param r_version Character scalar with an available R version.
#' @return A character vector showing the version for a given date
#' @export
#'
get_date_from_version <- function(r_version) {
  stopifnot(
    "`r_version` must be a character scalar." = is.character(r_version) &&
      length(r_version) == 1L
  )
  available_df <- available_df()
  max(available_df$date[available_df$`R.version` == r_version])
}

#' Get the Latest R Version and Packages
#' @param r_version Character. R version to look for, for example, "4.2.0". If a
#' nixpkgs revision is provided instead, this gets returned.
#' @return A character. The commit hash of the latest nixpkgs-unstable revision
#' @importFrom curl new_handle curl_fetch_memory handle_reset
#' @importFrom jsonlite fromJSON
#' @importFrom curl has_internet
#'
#' @export
get_latest <- function(r_version) {
  is_online <- has_internet()

  stopifnot(
    "r_version has to be a character scalar." = is.character(r_version) &&
      length(r_version) == 1L
  )

  # If the user provides a commit, then the commit gets used.
  # User needs to know which repo it belongs to
  if (nchar(r_version) == 40) {
    return(r_version)
  } else if (
    !(r_version %in%
      c(
        "bioc-devel",
        "r-devel-bioc-devel",
        "r-devel",
        "frozen-edge",
        "bleeding-edge",
        "latest-upstream"
      )) &&
      all(
        r_version > Filter(function(x) ("latest-upstream" != x), available_r())
      )
  ) {
    stop(
      "The provided R version is too recent,\nand not yet included in `nixpkgs`.\n",
      "You can list available versions using `available_r()`.\n",
      "You can also use a date, see `available_dates()`.\n",
      "You can also directly provide a commit, but you need \n",
      "to make sure it points to the right repo used by `rix()`.\n",
      "You can also use 'r-devel', 'r-devel-bioc-devel', bioc-devel'\n",
      "'bleeding-edge' and 'frozen-edge'."
    )
  } else if (
    !(r_version %in%
      c(
        "r-devel-bioc-devel",
        "r-devel",
        "bioc-devel",
        "bleeding-edge",
        "frozen-edge",
        available_r()
      ))
  ) {
    stop(
      "The provided R version is too recent,\nand not yet included in `nixpkgs`.\n",
      "You can list available versions using `available_r()`.\n",
      "You can also use a date, see `available_dates()`.\n",
      "You can also directly provide a commit, but you need \n",
      "to make sure it points to the right repo used by `rix()`.\n",
      "You can also use 'r-devel', 'r-devel-bioc-devel', bioc-devel'\n",
      "'bleeding-edge' and 'frozen-edge'."
    )
  } else if (!is_online) {
    stop("ERROR! You don't seem to be connected to the internet.")
  } else if (r_version == "bleeding-edge") {
    latest_commit <- "refs/heads/r-daily"
  } else if (r_version == "bioc-devel") {
    latest_commit <- "refs/heads/r-bioc-devel"
  } else if (r_version == "r-devel") {
    latest_commit <- "refs/heads/r-devel"
  } else if (r_version == "r-devel-bioc-devel") {
    latest_commit <- "refs/heads/r-devel-bioc-devel"
  } else {
    latest_commit <- get_right_commit(r_version)
  }
  latest_commit
}


#' Resolve the nixpkgs commit or date for an R version.
#' @param r_version Character scalar with an available R version or special channel.
#' @return Character scalar with a commit hash, ref or snapshot date.
#' @export
get_right_commit <- function(r_version) {
  stopifnot(
    "`r_version` must be a character scalar." = is.character(r_version) &&
      length(r_version) == 1L
  )
  if (r_version == "frozen-edge") {
    # nolint next: line_length_linter
    api_url <- "https://api.github.com/repos/rstats-on-nix/nixpkgs/commits?sha=r-daily"
  } else if (
    r_version %in% Filter(function(x) `!=`(x, "latest-upstream"), available_r())
  ) {
    # all but latest-upstream
    # If a user provides an R version, use most recent date for that version
    return(get_date_from_version(r_version))
  } else {
    # nolint next: line_length_linter
    api_url <- "https://api.github.com/repos/NixOS/nixpkgs/commits?sha=master"
  }

  # handle to get error for status code 404
  h <- curl::new_handle(failonerror = TRUE)

  # Add GITHUB_PAT authorization if available
  token <- Sys.getenv("GITHUB_PAT")
  if (nzchar(token)) {
    curl::handle_setheaders(h, Authorization = paste("token", token))
  }

  req <- try_get_request(url = api_url, handle = h)

  curl::handle_reset(h)

  commit_data <- jsonlite::fromJSON(rawToChar(req$content))
  latest_commit <- commit_data$sha[1]

  return(latest_commit)
}


#' Fetch Contents from a URL into Memory
#'
#' Fetch If Available and Stop with Propagating the Curl Error. Also Show URL
#' for context.
#' @param url Character scalar with the request URL.
#' @param handle A curl handle created with `curl::new_handle()`.
#' @param extra_diagnostics Optional character diagnostics appended to errors.
#' @return The curl response object.
#' @export
try_get_request <- function(url, handle, extra_diagnostics = NULL) {
  stopifnot(
    "`url` must be a character scalar." = is.character(url) &&
      length(url) == 1L,
    "`extra_diagnostics` must be NULL or character." = is.null(
      extra_diagnostics
    ) ||
      is.character(extra_diagnostics)
  )
  tryCatch(
    {
      req <- curl::curl_fetch_memory(url, handle)
    },
    error = function(e) {
      stop(
        "Request `curl::curl_fetch_memory(",
        paste0("url = ", "'", url, "'", ")` "),
        "failed:\n ",
        e$message[1],
        extra_diagnostics,
        call. = FALSE
      )
    }
  )

  return(req)
}

#' make_nixpkgs_url Find the Right Nix Revision
#' @param r_ver Character. R version to look for, for example, "4.2.0". If a
#' nixpkgs revision is provided instead, this gets returned.
#' @param date Character. Snapshot date to use for building env.
#' @return A list with `url`, `latest_commit`, `r_ver` and `sha256`.
#'
#' @examples
#' make_nixpkgs_url("4.2.0")
#' @export
make_nixpkgs_url <- function(r_ver = NULL, date = NULL) {
  stopifnot(
    "`r_ver` must be NULL or a character scalar." = is.null(r_ver) ||
      (is.character(r_ver) && length(r_ver) == 1L),
    "`date` must be NULL or a character scalar." = is.null(date) ||
      (is.character(date) && length(date) == 1L),
    "Provide `r_ver` or `date`." = !(is.null(r_ver) && is.null(date))
  )
  if (is.null(date)) {
    if (r_ver %in% c("latest-upstream")) {
      github_repo <- "NixOS/nixpkgs/"
    } else {
      github_repo <- "rstats-on-nix/nixpkgs/"
    }

    latest_commit <- get_latest(r_ver)

    nix_url <- paste0(
      "https://github.com/",
      github_repo,
      "archive/",
      latest_commit,
      ".tar.gz"
    )

    sha256 <- if (grepl("^refs/heads/", latest_commit)) {
      NULL
    } else if (grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", latest_commit)) {
      df <- available_df()
      if ("sha256" %in% names(df)) {
        sha <- df$sha256[match(latest_commit, df$date)]
        if (is.na(sha)) NULL else sha
      } else {
        NULL
      }
    } else {
      try_get_nix_tarball_hash(nix_url)
    }

    list(
      "url" = nix_url,
      "latest_commit" = latest_commit,
      "r_ver" = r_ver,
      "sha256" = sha256
    )
  } else {
    nix_url <- paste0(
      "https://github.com/rstats-on-nix/nixpkgs/archive/",
      date,
      ".tar.gz"
    )

    df <- available_df()
    sha256 <- if ("sha256" %in% names(df)) {
      sha <- df$sha256[match(date, df$date)]
      if (is.na(sha)) NULL else sha
    } else {
      NULL
    }

    list(
      "url" = nix_url,
      "latest_commit" = date,
      "r_ver" = get_version_from_date(date),
      "sha256" = sha256
    )
  }
}

#' detect_versions Detects If CRAN Packages Need to Be Downloaded from the
#' archive.
#' @param r_pkgs A list of packages, to get from CRAN (either current packages
#'   or archived packages).
#' @return A list of two elements, "cran_packages" and "archive_packages"
#' @export
detect_versions <- function(r_pkgs) {
  stopifnot(
    "`r_pkgs` must be NULL or character." = is.null(r_pkgs) ||
      is.character(r_pkgs)
  )
  if (any(grepl("@", r_pkgs))) {
    cran_packages <- Filter(function(x) (!grepl("@", x)), r_pkgs)
    archive_packages <- Filter(function(x) (grepl("@", x)), r_pkgs)

    # then concatenate cran_packages and r_pkgs
    # and archive_packages and git_pkgs
    # fetchgit will handle redirecting git_pkgs to nix.fetchgit
    # and archive_packges to nix.fetchzip
    output <- list(
      "cran_packages" = cran_packages,
      "archive_packages" = archive_packages
    )
  } else {
    output <- list(
      "cran_packages" = r_pkgs,
      "archive_packages" = NULL
    )
  }

  output
}

#' detect_os Detects the Current OS
#' @return A character. One of Linux or Darwin (Windows is also Linux)
#'
#' @examples
#' detect_os()
#' @export
detect_os <- function() {
  os <- Sys.info()["sysname"]
  if (os == "Windows") {
    "Linux"
  } else {
    os
  }
}

#' Read and Parse an `renv.lock` File
#'
#' Reads `renv.lock` if it exists and can be parsed as json.
#'
#' @param renv_lock_path location of the `renv.lock` file, defaults to
#' `"renv.lock"`
#'
#' @return the result of reading `renv.lock` with [jsonlite::read_json]
#'
#' @importFrom jsonlite read_json
#' @export
read_renv_lock <- function(renv_lock_path = "renv.lock") {
  stopifnot(
    "`renv_lock_path` must be a character scalar." = is.character(
      renv_lock_path
    ) &&
      length(renv_lock_path) == 1L
  )
  if (!file.exists(renv_lock_path)) {
    stop(renv_lock_path, " does not exist!")
  }
  tryCatch(
    renv_lock <- jsonlite::read_json(renv_lock_path),
    error = function(e) {
      stop("Error reading renv.lock file\n", e)
    }
  )
  renv_lock
}

#' Extract Remote Package Information from `renv.lock`
#'
#' Construct a list to be passed the `git_pkgs` argument of `rix()`
#' The list returned contains the information necessary to have nix attempt to
#' build the packages from their external repositories.
#'
#' @param renv_lock_remote_pkgs the list of package information from an
#' `renv.lock` file.
#' @param host the host of remote package, defaults to NULL meaning the
#' `RemoteHost` of the renv entry will be used.
#' currently supported hosts: 'api.github.com' 'gitlab.com'
#' see [remotes](https://remotes.r-lib.org/) for more.
#'
#' @return a list of lists with three elements named:
#'  `"package_name"`, `"repo_url"`, `"commit"`
#'
#' @examples
#' \dontrun{
#' renv_remote_pkgs(read_renv_lock()$Packages)
#' }
#' @export
renv_remote_pkgs <- function(
  renv_lock_remote_pkgs,
  host = NULL
) {
  stopifnot(
    "`renv_lock_remote_pkgs` must be a list." = is.list(renv_lock_remote_pkgs),
    "`host` must be NULL or a character scalar." = is.null(host) ||
      (is.character(host) && length(host) == 1L)
  )
  # , "bitbucket", "git", "local", "svn", "url", "version", "cran", "bioc"
  supported_pkg_hosts <- c("api.github.com", "gitlab.com")
  if (!(is.null(host) || isTRUE(host %in% supported_pkg_hosts))) {
    stop("Unsupported remote host: ", host)
  }
  initial_host_state <- host
  git_pkgs <- vector(mode = "list", length = length(renv_lock_remote_pkgs))
  names(git_pkgs) <- names(renv_lock_remote_pkgs)
  for (i in seq_along(renv_lock_remote_pkgs)) {
    renv_lock_pkg_info <- renv_lock_remote_pkgs[[i]]
    pkg_remote_host <- renv_lock_pkg_info$RemoteHost
    missing_remote_host <- length(pkg_remote_host) == 0L ||
      identical(pkg_remote_host, "") ||
      isTRUE(is.na(pkg_remote_host))
    if (is.null(host)) {
      if (missing_remote_host) {
        stop(
          "Not a package installed from a remote outside of the main package repositories\n",
          "renv_remote_pkgs() only handles pkgs where RemoteHost is specified"
        )
      } else if (isTRUE(pkg_remote_host %in% supported_pkg_hosts)) {
        host <- pkg_remote_host
      } else {
        stop(
          renv_lock_pkg_info$Package,
          " has unsupported remote host: ",
          pkg_remote_host,
          "\nSupported hosts are: ",
          paste0(supported_pkg_hosts, collapse = ", ")
        )
      }
    } else {
      if (!identical(host, pkg_remote_host)) {
        stop(
          "Remote host (",
          if (missing_remote_host) "none" else pkg_remote_host,
          ") of ",
          renv_lock_pkg_info$Package,
          " does not match the provided host (",
          host,
          ")"
        )
      }
    }

    pkg_info <- vector(mode = "list", length = 3)
    names(pkg_info) <- c("package_name", "repo_url", "commit")
    switch(
      host,
      "api.github.com" = {
        pkg_info[[1]] <- renv_lock_pkg_info$Package
        pkg_info[[2]] <- paste0(
          # RemoteHost is listed as api.github.com for some reason
          "https://github.com/",
          renv_lock_pkg_info$RemoteUser,
          "/",
          renv_lock_pkg_info$RemoteRepo
        )
        pkg_info[[3]] <- renv_lock_pkg_info$RemoteSha
      },
      "gitlab.com" = {
        pkg_info[[1]] <- renv_lock_pkg_info$Package
        pkg_info[[2]] <- paste0(
          "https://",
          renv_lock_pkg_info$RemoteHost,
          "/",
          renv_lock_pkg_info$RemoteUser,
          "/",
          renv_lock_pkg_info$RemoteRepo
        )
        pkg_info[[3]] <- renv_lock_pkg_info$RemoteSha
      }
    )
    host <- initial_host_state
    git_pkgs[[i]] <- pkg_info
  }
  git_pkgs
}

#' Extract R Version from `renv.lock`
#'
#' @param renv_lock `renv.lock` file from which to get the R version
#' @param override_r_ver Character, override the R version defined in the
#'   `renv.lock` file with another version. This is especially useful if
#'   the `renv.lock` file lists a version of R not (yet) available through Nix.
#'   Can also be a date.
#'
#' @return a length 1 character vector with the version of R recorded in
#'  renv.lock
#'
#' @examples
#' \dontrun{
#' rix(r_ver = renv_lock_r_ver())
#' }
#' @export
renv_lock_r_ver <- function(renv_lock, override_r_ver = NULL) {
  stopifnot(
    "`renv_lock` must be a list." = is.list(renv_lock),
    "`override_r_ver` must be NULL or a character scalar." = is.null(
      override_r_ver
    ) ||
      (is.character(override_r_ver) && length(override_r_ver) == 1L)
  )
  if (is.null(override_r_ver)) {
    renv_lock$R$Version
  } else {
    override_r_ver
  }
}
