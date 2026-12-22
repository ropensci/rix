#' Return the SRI Hash of a Path Using `nix hash path --sri path` if Nix Is
#' available locally
#' @param repo_url URL to Git repository
#' @param commit Commit hash (SHA-1)
#' @param ... Further arguments passed down to methods.
#' @return list with following elements:
#' - `sri_hash`: string with SRI hash of the NAR serialization of a GitHub repo
#'      at a given deterministic git commit ID (SHA-1)
#' - `deps`: list with three elements: 'package', its 'imports' and its 'remotes'
#' @noRd
nix_hash <- function(repo_url, commit, ...) {
  if (grepl("cran.*Archive.*", repo_url)) {
    hash_cran(repo_url = repo_url)
  } else if (grepl("^https://", repo_url)) {
    hash_git(repo_url = repo_url, commit, ...)
  } else {
    stop(
      "repo_url argument is wrong. Please provide a URL to a Git repository",
      " (GitHub, GitLab, or other Git https host), or to the CRAN Archive to install a",
      " package from the CRAN archive."
    )
  }
}

#' Generate Regex Patterns for Git Hosting Platforms
#'
#' @param platform Either "github", "gitlab", or "git" for custom Git hosting
#' platforms
#' @param url String with URL to the repository (required for "git" platform)
#' @return A list with regex patterns for the given platform:
#' - `has_subdir_pattern`: Pattern to check if a URL has a subdirectory
#' - `extract_subdir_pattern`: Pattern to extract the subdirectory from a URL
#' - `archive_path`: Path segment used for archive URLs
#' - `repo_url_short_pattern`: Pattern to extract username/repo from archive URLs
#' - `base_url`: Base URL prefix for constructing repository archive URLs
#' @noRd
get_git_regex <- function(platform, url = NULL) {
  # Define platform-specific parameters
  platforms <- list(
    github = list(
      name = "github",
      domain = "github\\.com",
      archive_path = "archive/"
    ),
    gitlab = list(
      name = "gitlab",
      domain = "gitlab\\.com",
      archive_path = "-/archive/"
    ),
    git = list(
      name = "git",
      domain = NULL, # Will be extracted from URL
      archive_path = "archive/" # Default to GitHub-style
    )
  )

  # Get platform configuration or error if invalid
  if (!platform %in% names(platforms)) {
    stop("Platform must be 'github', 'gitlab', or 'git'", call. = FALSE)
  }

  cfg <- platforms[[platform]]

  # For custom Git hosts, extract domain from URL
  if (platform == "git") {
    if (is.null(url)) {
      stop("URL parameter is required for 'git' platform", call. = FALSE)
    }
    # Extract domain from URL (e.g., "codefloe.com" from "https://codefloe.com/...")
    domain_match <- regmatches(
      url,
      regexpr("https://([^/]+)", url, perl = TRUE)
    )
    domain_raw <- sub("https://", "", domain_match)
    # Escape dots for regex
    domain <- gsub("\\.", "\\\\.", domain_raw)
    # Set domain and base_url
    cfg$domain <- domain
    cfg$base_url <- paste0("https://", domain_raw)
  } else {
    cfg$base_url <- paste0("https://", cfg$name, ".com")
  }

  # Build base patterns for reuse
  domain <- cfg$domain
  domain_prefix <- paste0("https://", gsub("\\\\\\.", ".", domain))
  repo_path <- paste0(domain_prefix, "/[^/]+/[^/]+")

  # Generate patterns dynamically based on the config
  list(
    has_subdir_pattern = paste0(repo_path, "/.+/", cfg$archive_path),
    extract_subdir_pattern = paste0(
      repo_path,
      "/(.+)/",
      cfg$archive_path,
      ".*"
    ),
    archive_path = cfg$archive_path,
    repo_url_short_pattern = paste0(
      domain_prefix,
      "/([^/]+/[^/]+).*"
    ),
    base_url = cfg$base_url
  )
}

#' Return the SRI Hash of a URL with .tar.gz
#' @param url String with URL ending with `.tar.gz`
#' @param repo_url URL to GitHub repository, NULL if CRAN archive
#' @param commit Commit hash, NULL if CRAN archive
#' @param is_python Logical, if TRUE, we look for a pyproject.toml file
#' @param ... Further arguments passed down to methods.
#' @return list with following elements:
#' - `sri_hash`: string with SRI hash of the NAR serialization of a GitHub repo
#'      at a given deterministic git commit ID (SHA-1)
#' - `deps`: list with three elements: 'package', its 'imports' and its 'remotes'
#' @importFrom curl new_handle handle_setheaders curl_fetch_disk
#' @noRd
hash_url <- function(
  url,
  repo_url = NULL,
  commit = NULL,
  is_python = FALSE,
  ...
) {
  tdir <- tempdir()

  tmpdir <- file.path(
    tdir,
    paste0("repo_hash_url_", paste0(sample(letters, 5), collapse = ""))
  )
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  path_to_folder <- tempfile(pattern = "file", tmpdir = tmpdir, fileext = "")
  dir.create(path_to_folder, recursive = TRUE)

  path_to_tarfile <- paste0(path_to_folder, "/package_tar_gz")
  path_to_src <- paste0(path_to_folder, "/package_src")

  dir.create(path_to_src, recursive = TRUE)
  path_to_src <- normalizePath(path_to_src)

  dir.create(path_to_tarfile, recursive = TRUE)

  path_to_tarfile <- normalizePath(path_to_tarfile)

  h <- curl::new_handle(failonerror = TRUE, followlocation = TRUE)

  # extra diagnostics
  extra_diagnostics <-
    c(
      "\nIf it's a GitHub repo, check the url and commit.\n",
      "Are these correct? If it's an archived CRAN package, check the name\n",
      "of the package and the version number.\n",
      paste0("Failing repo: ", url)
    )

  tar_file <- file.path(path_to_tarfile, "package.tar.gz")

  # Determine platform: github, gitlab, or generic git
  if (grepl("github", url)) {
    platform <- "github"
  } else if (grepl("gitlab", url)) {
    platform <- "gitlab"
  } else if (grepl("cran", url)) {
    platform <- "cran"
  } else if (grepl("pypi.org", url) || grepl("pythonhosted.org", url)) {
    platform <- "pypi"
  } else if (grepl("^https://", url) && grepl("archive/.*\\.tar\\.gz$", url)) {
    # Generic Git host (Forgejo, Gitea, cgit, etc.)
    platform <- "git"
  } else {
    stop(
      "repo_url argument should be a URL to a Git repository ",
      "(GitHub, GitLab, or other Git host), a CRAN archive, or a PyPI package.\n"
    )
  }

  # Add GITHUB_PAT authorization header for private GitHub repos
  if (platform == "github") {
    token <- Sys.getenv("GITHUB_PAT")
    if (nzchar(token)) {
      handle_setheaders(h, Authorization = paste("token", token))
    }
  }

  # set the root URL for the download
  root_url <- url

  # if GitHub, GitLab, or other Git URL with a subdirectory, we need to adjust the root_url
  # because only entire repos can be downloaded)
  if (platform %in% c("github", "gitlab", "git")) {
    # Get regex patterns for the platform
    # For custom Git hosts, pass the URL to extract domain
    # Use repo_url if available (from hash_git), otherwise use url
    url_for_pattern <- if (!is.null(repo_url)) repo_url else url
    if (platform == "git") {
      patterns <- get_git_regex(platform, url = url_for_pattern)
    } else {
      patterns <- get_git_regex(platform)
    }
    username_repo <- sub(
      patterns$repo_url_short_pattern,
      "\\1",
      url_for_pattern
    )
    has_subdir <- grepl(patterns$has_subdir_pattern, url)
    if (has_subdir) {
      base_repo_url <- paste0(patterns$base_url, "/", username_repo)
      root_url <- paste0(
        base_repo_url,
        "/",
        patterns$archive_path,
        commit,
        ".tar.gz"
      )
    }
  }

  try_download(
    url = root_url,
    file = tar_file,
    handle = h,
    extra_diagnostics = extra_diagnostics
  )

  # Check if downloaded file is a gzip archive (magic bytes 1f 8b)
  magic_bytes <- tryCatch(
    readBin(tar_file, what = "raw", n = 2),
    error = function(e) raw(0)
  )
  is_gzip <- length(magic_bytes) == 2 &&
    identical(magic_bytes, as.raw(c(0x1f, 0x8b)))

  if (!is_gzip) {
    first_lines <- tryCatch(
      readLines(tar_file, n = 5, warn = FALSE, encoding = "UTF-8"),
      error = function(e) character(0)
    )
    if (
      any(grepl(
        "<!DOCTYPE html|<html|<title>Sign in|<title>One moment",
        first_lines,
        ignore.case = TRUE
      ))
    ) {
      stop(
        "Downloaded file from ",
        root_url,
        " is an HTML page rather than a tar.gz archive. ",
        "The server may require authentication or have anti-bot protections enabled.",
        call. = FALSE
      )
    } else {
      stop(
        "Downloaded file from ",
        root_url,
        " is not a valid gzip archive.",
        call. = FALSE
      )
    }
  }

  suppressWarnings(untar(tar_file, exdir = path_to_src))

  extracted_files <- list.files(path_to_src)
  if (length(extracted_files) == 0) {
    stop("Failed to extract archive from ", root_url, call. = FALSE)
  }

  # when fetching from GitHub archive; e.g.,
  # https://github.com/rap4all/housing/archive/1c860959310b80e67c41f7bbdc3e84cef00df18e.tar.gz")
  # package_src will uncompressed contents in
  # subfolder "housing-1c860959310b80e67c41f7bbdc3e84cef00df18e"
  path_to_source_root <- file.path(
    path_to_src,
    extracted_files[1]
  )

  sri_hash <- nix_sri_hash(path = path_to_source_root)

  # set the path to the r folder containing the DESCRIPTION file
  path_to_r <- path_to_source_root

  # if GitHub, GitLab, or other Git platform URL with a subdirectory, we need to
  # adjust the path
  if (platform %in% c("github", "gitlab", "git") && has_subdir) {
    url_subdir <- sub(patterns$extract_subdir_pattern, "\\1", url)
    path_to_r <- file.path(path_to_source_root, url_subdir)
  }

  paths <- list.files(
    path_to_r,
    full.names = TRUE,
    recursive = TRUE
  )

  # For Python/PyPI, we don't have DESCRIPTION, so desc_path might be empty
  if (isTRUE(is_python)) {
    desc_path <- NULL
  } else {
    desc_path <- grep(
      file.path(path_to_r, "DESCRIPTION"),
      paths,
      value = TRUE
    )
    if (length(desc_path) == 0) {
      desc_path <- NULL
    }
  }

  # Check for pyproject.toml if we are in python mode
  if (isTRUE(is_python)) {
    pyproject_path <- grep(
      file.path(path_to_r, "pyproject.toml"),
      paths,
      value = TRUE
    )
    if (length(pyproject_path) > 0) {
      # Check if it's the root pyproject.toml
      # We prefer the one at the root
      pyproject_path <- pyproject_path[which.min(nchar(pyproject_path))]
    } else {
      stop(
        "Python packages from GitHub and PyPI are only available if they use pyproject.toml"
      )
    }
  } else {
    pyproject_path <- NULL
  }

  if (platform == "github") {
    commit_date <- get_commit_date(username_repo, commit, platform = "github")
  } else if (platform == "gitlab") {
    commit_date <- get_commit_date(username_repo, commit, platform = "gitlab")
  } else if (platform == "git") {
    # For Forgejo/Gitea platforms, use their API
    commit_date <- get_commit_date(
      username_repo,
      commit,
      platform = "git",
      base_url = patterns$base_url
    )
  } else {
    # For other platforms without API support, use current date as fallback
    commit_date <- Sys.Date()
  }

  if (!is.null(desc_path)) {
    deps <- get_imports(desc_path, commit_date, ...)
  } else if (!is.null(pyproject_path) && length(pyproject_path) > 0) {
    deps <- get_py_imports(pyproject_path)
  } else {
    deps <- list(package = NULL, imports = NULL, remotes = NULL)
  }

  return(
    list(
      "sri_hash" = sri_hash,
      "deps" = deps
    )
  )
}

#' Obtain Nix SHA-256 Hash of a Directory in SRI Format (base64)
#'
#' @param path Path to directory to hash
#' @return string with SRI hash specification
#' @noRd
nix_sri_hash <- function(path) {
  if (length(path) == 0 || !dir.exists(path)) {
    stop("Directory ", path, " does not exist", call. = FALSE)
  }
  has_nix_shell <- nix_shell_available()
  if (isFALSE(has_nix_shell)) {
    stop_no_nix_shell()
  }

  # not needed for Nix R sessions, workaround on Debian and Debian-based
  # systems with nix installed
  # nolint start: object_name_linter
  LD_LIBRARY_PATH_default <- Sys.getenv("LD_LIBRARY_PATH")
  needs_ld_fix <- isFALSE(nzchar(Sys.getenv("NIX_STORE"))) &&
    nzchar(LD_LIBRARY_PATH_default)
  # nolint end

  if (isTRUE(needs_ld_fix)) {
    # On Debian and Debian-based systems, like Ubuntu 22.04, we found that a
    # preset `LD_LIBRARY_PATH` environment variable in the system's R session
    # leads to errors like
    # nix-hash: /usr/lib/x86_64-linux-gnu/libc.so.6: version `GLIBC_2.38'
    # not found (required by nix-hash)
    # nix-hash: /usr/lib/x86_64-linux-gnu/libc.so.6: version `GLIBC_2.38'
    # not found (required by # nolint next: line_length_linter
    # /nix/store/4z754a0vzl98asv0pa95i5d9szw5jqbs-lowdown-1.0.2-lib/lib/liblowdown.so.3)
    # etc...
    # for both `nix-hash`; it occurs via
    # `sys::exec_internal`, `base::system()` or `base::system2()` from R.
    # Therefore, we set it to `""` and set  back the default (old)
    # `LD_LIBRARY_PATH` when `with_nix()` exits.
    fix_ld_library_path()
  }

  cmd <- "nix-hash"
  args <- c("--type", "sha256", "--sri", path)
  proc <- sys::exec_internal(
    cmd = cmd,
    args = args
  )

  poll_sys_proc_blocking(
    cmd = paste(cmd, paste(args, collapse = " ")),
    proc = proc,
    what = cmd,
    message_type = "quiet"
  )

  if (isTRUE(needs_ld_fix)) {
    # set old LD_LIBRARY_PATH (only if non-Nix R session, and if it wasn't
    # `""`)
    on.exit(
      Sys.setenv(LD_LIBRARY_PATH = LD_LIBRARY_PATH_default),
      add = TRUE
    )
  }

  sys::as_text(proc$stdout)
}


#' Try to Get the Nix Base32 SHA256 Hash of a Tarball URL Using
#' `nix-prefetch-url`
#' @param url Character. URL to the tarball (e.g., a GitHub archive URL).
#' @return Character string with the Nix base32 hash, or NULL if unavailable.
#' @noRd
try_get_nix_tarball_hash <- function(url) {
  has_nix <- nzchar(Sys.which("nix-prefetch-url"))
  if (isFALSE(has_nix)) {
    return(NULL)
  }

  LD_LIBRARY_PATH_default <- Sys.getenv("LD_LIBRARY_PATH")
  needs_ld_fix <- isFALSE(nzchar(Sys.getenv("NIX_STORE"))) &&
    nzchar(LD_LIBRARY_PATH_default)

  if (isTRUE(needs_ld_fix)) {
    fix_ld_library_path()
    on.exit(Sys.setenv(LD_LIBRARY_PATH = LD_LIBRARY_PATH_default), add = TRUE)
  }

  proc <- sys::exec_internal(
    cmd = "nix-prefetch-url",
    args = c("--unpack", url)
  )

  if (proc$status != 0) {
    return(NULL)
  }

  hash <- sys::as_text(proc$stdout)
  hash <- trimws(hash)
  if (!nzchar(hash)) {
    return(NULL)
  }
  hash
}


#' Return the SRI Hash of a CRAN Package Source Using `nix hash path --sri path`
#' @param repo_url URL to CRAN package source
#' @noRd
hash_cran <- function(repo_url) {
  # list contains `sri_hash` and `deps` elements
  list_sri_hash_deps <- hash_url(url = repo_url)

  return(list_sri_hash_deps)
}

#' Return the SRI Hash of a GitHub Repository at a Given Unique Commit ID
#'
#' @details `hash_git` will retrieve an archive of the repository URL
#' <https://github.com/<user>/<repo> at a given commit ID. It will fetch
#' a .tar.gz file from
#' <https://github.com/<user>/<repo>/archive/<commit-id>.tar.gz. Then, it will
#' ungzip and unarchive the downloaded `tar.gz` file. Then, on the extracted
#' directory, it will run `nix-hash`
#' (NAR) hash
#' NAR
#' Fallback: Clone Git Repository and Return SRI Hash and Dependencies
#'
#' @param repo_url URL to Git repository
#' @param commit Commit hash
#' @param is_python Logical, if TRUE, we look for a pyproject.toml file
#' @param ... Further arguments passed down to methods.
#' @return list with sri_hash and deps elements
#' @noRd
hash_git_clone <- function(
  repo_url,
  commit,
  is_python = FALSE,
  ...
) {
  if (!nzchar(Sys.which("git"))) {
    stop("`git` command line tool is not available.", call. = FALSE)
  }

  tdir <- tempdir()
  tmpdir <- file.path(
    tdir,
    paste0("repo_hash_clone_", paste0(sample(letters, 5), collapse = ""))
  )
  dir.create(tmpdir, recursive = TRUE)
  on.exit(unlink(tmpdir, recursive = TRUE, force = TRUE), add = TRUE)

  clone_url <- if (grepl("\\.git$", repo_url)) {
    repo_url
  } else {
    paste0(repo_url, ".git")
  }

  old_git_prompt <- Sys.getenv("GIT_TERMINAL_PROMPT", unset = NA)
  Sys.setenv(GIT_TERMINAL_PROMPT = "0")
  on.exit(
    if (is.na(old_git_prompt)) {
      Sys.unsetenv("GIT_TERMINAL_PROMPT")
    } else {
      Sys.setenv(GIT_TERMINAL_PROMPT = old_git_prompt)
    },
    add = TRUE
  )

  shallow_success <- tryCatch(
    {
      init_proc <- sys::exec_internal("git", c("init", tmpdir), error = FALSE)
      if (init_proc$status != 0) {
        FALSE
      } else {
        remote_proc <- sys::exec_internal(
          "git",
          c("-C", tmpdir, "remote", "add", "origin", clone_url),
          error = FALSE
        )
        if (remote_proc$status != 0) {
          FALSE
        } else {
          fetch_proc <- sys::exec_internal(
            "git",
            c("-C", tmpdir, "fetch", "--depth", "1", "origin", commit),
            error = FALSE
          )
          if (fetch_proc$status == 0) {
            co_proc <- sys::exec_internal(
              "git",
              c("-C", tmpdir, "checkout", "FETCH_HEAD"),
              error = FALSE
            )
            co_proc$status == 0
          } else {
            FALSE
          }
        }
      }
    },
    error = function(e) FALSE
  )

  if (!isTRUE(shallow_success)) {
    unlink(tmpdir, recursive = TRUE, force = TRUE)
    dir.create(tmpdir, recursive = TRUE)
    clone_proc <- sys::exec_internal(
      "git",
      c("clone", clone_url, tmpdir),
      error = FALSE
    )
    if (clone_proc$status != 0) {
      clone_proc <- sys::exec_internal(
        "git",
        c("clone", repo_url, tmpdir),
        error = FALSE
      )
      if (clone_proc$status != 0) {
        stop("Failed to clone git repository from ", repo_url, call. = FALSE)
      }
    }
    co_proc <- sys::exec_internal(
      "git",
      c("-C", tmpdir, "checkout", commit),
      error = FALSE
    )
    if (co_proc$status != 0) {
      stop(
        "Failed to checkout commit ",
        commit,
        " in repository ",
        repo_url,
        call. = FALSE
      )
    }
  }

  commit_date <- tryCatch(
    {
      date_proc <- sys::exec_internal(
        "git",
        c("-C", tmpdir, "log", "-1", "--format=%cI", "HEAD"),
        error = FALSE
      )
      if (date_proc$status == 0) {
        trimws(sys::as_text(date_proc$stdout))
      } else {
        Sys.Date()
      }
    },
    error = function(e) Sys.Date()
  )

  # Remove .git folder before hashing so hash matches working tree
  unlink(file.path(tmpdir, ".git"), recursive = TRUE, force = TRUE)

  sri_hash <- nix_sri_hash(path = tmpdir)

  paths <- list.files(tmpdir, full.names = TRUE, recursive = TRUE)

  if (isTRUE(is_python)) {
    desc_path <- NULL
    pyproject_path <- grep(
      file.path(tmpdir, "pyproject.toml"),
      paths,
      value = TRUE
    )
    if (length(pyproject_path) > 0) {
      pyproject_path <- pyproject_path[which.min(nchar(pyproject_path))]
    } else {
      stop(
        "Python packages from Git are only available if they use pyproject.toml",
        call. = FALSE
      )
    }
  } else {
    pyproject_path <- NULL
    desc_path <- grep(file.path(tmpdir, "DESCRIPTION"), paths, value = TRUE)
    if (length(desc_path) == 0) {
      desc_path <- NULL
    }
  }

  if (!is.null(desc_path)) {
    deps <- get_imports(desc_path, commit_date, ...)
  } else if (!is.null(pyproject_path) && length(pyproject_path) > 0) {
    deps <- get_py_imports(pyproject_path)
  } else {
    deps <- list(package = NULL, imports = NULL, remotes = NULL)
  }

  list(
    sri_hash = sri_hash,
    deps = deps
  )
}

#' Return the SRI Hash of a GitHub Repository at a Given Unique Commit ID
#'
#' @details `hash_git` will retrieve an archive of the repository URL
#' <https://github.com/<user>/<repo> at a given commit ID. It will fetch
#' a .tar.gz file from
#' <https://github.com/<user>/<repo>/archive/<commit-id>.tar.gz. Then, it will
#' ungzip and unarchive the downloaded `tar.gz` file. Then, on the extracted
#' directory, it will run `nix-hash`
#' (NAR) hash
#' NAR
#' @param repo_url URL to GitHub repository
#' @param commit Commit hash
#' @param ... Further arguments passed down to methods.
#' @return list with following elements:
#' - `sri_hash`: string with SRI hash of the NAR serialization of a GitHub repo
#'      at a given deterministic git commit ID (SHA-1)
#' - `deps`: list with three elements: 'package', its 'imports' and its 'remotes'
#' @noRd
hash_git <- function(repo_url, commit, ...) {
  trailing_slash <- grepl("/$", repo_url)
  if (isTRUE(trailing_slash)) {
    slash <- ""
  } else {
    slash <- "/"
  }

  if (grepl("github", repo_url)) {
    url <- paste0(repo_url, slash, "archive/", commit, ".tar.gz")
  } else if (grepl("gitlab", repo_url)) {
    url <- paste0(repo_url, slash, "-/archive/", commit, ".tar.gz")
  } else {
    # For other Git hosts (Forgejo, Gitea, cgit, etc.), try GitHub-style first
    # as it's the most common pattern
    url <- paste0(repo_url, slash, "archive/", commit, ".tar.gz")
  }

  # Attempt fast archive download first; if that fails, fallback to git clone
  out <- tryCatch(
    hash_url(url, repo_url, commit, ...),
    error = function(e) {
      if (nzchar(Sys.which("git"))) {
        tryCatch(
          hash_git_clone(repo_url, commit, ...),
          error = function(clone_err) {
            # If git clone also fails, re-throw the original error with its diagnostics
            stop(e)
          }
        )
      } else {
        stop(e)
      }
    }
  )

  out
}


#' Try Download Contents of a URL onto File on Disk
#'
#' Fetch if Available and Stop with Propagating the Curl Error. Also Show URL
#' for context
#' @noRd
try_download <- function(
  url,
  file,
  handle = curl::new_handle(failonerror = TRUE),
  extra_diagnostics = NULL
) {
  tryCatch(
    {
      req <- curl::curl_fetch_disk(url, path = file, handle = handle)
    },
    error = function(e) {
      stop(
        "Request `curl::curl_fetch_disk()` failed:\n",
        e$message[1],
        extra_diagnostics,
        call. = FALSE
      )
    }
  )
}

#' Finds Dependencies of a Python Package from pyproject.toml
#' @param path path to pyproject.toml
#' @return List with imports
#' @noRd
get_py_imports <- function(path) {
  lines <- readLines(path)

  # Simple parser for [project] dependencies
  # We look for "dependencies = [" and then read until "]"

  # Find start of dependencies
  start_idx <- grep("^dependencies\\s*=\\s*\\[", lines)

  if (length(start_idx) == 0) {
    return(list(package = NULL, imports = NULL, remotes = NULL))
  }

  # Use the first occurrence (usually under [project])
  start_idx <- start_idx[1]

  # Collect lines until we find the closing bracket
  deps_content <- lines[start_idx]
  curr_idx <- start_idx

  while (!grepl("\\]", lines[curr_idx]) && curr_idx < length(lines)) {
    curr_idx <- curr_idx + 1
    deps_content <- paste(deps_content, lines[curr_idx])
  }

  # Extract strings inside the list
  # Remove "dependencies =" part
  deps_content <- sub("^dependencies\\s*=\\s*", "", deps_content)

  # Remove brackets
  deps_content <- gsub("\\[|\\]", "", deps_content)

  # Split by comma
  deps <- strsplit(deps_content, ",")[[1]]

  # Clean up: remove quotes and whitespace
  deps <- gsub("[\"']", "", deps)

  # Remove comments if any (e.g. "package # comment")
  deps <- sub("#.*", "", deps)

  deps <- trimws(deps)

  # Remove empty strings
  deps <- deps[deps != ""]

  # Handle version specifiers (e.g. "numpy>=1.20")
  # We just want the package name for Nix (usually)
  # But Nix python packages often align with PyPI names.
  # We just need the names to look them up in pkgs.python3packages

  # Basic extraction of name (everything before >=, ==, <, >, etc., but also space)
  # Some might be "package ; sys_platform..."
  deps <- sub("([a-zA-Z0-9_.-]+).*", "\\1", deps)

  return(list(
    package = NULL, # We could extract name from pyproject.toml too if needed
    imports = deps,
    remotes = NULL
  ))
}
