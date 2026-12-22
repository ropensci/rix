#' fetchgit Downloads and installs a package hosted of Git
#' @param git_pkg A list of three elements: "package_name", the name of the
#'   package, "repo_url", the repository's url, "commit", the commit hash of
#'   interest.
#' @param ... Further arguments passed down to methods.
#' @param .depth Integer recursion depth for remote dependency resolution.
#' @return A character. The Nix definition to download and build the R package
#'   from GitHub.
#' @export
fetchgit <- function(git_pkg, ..., .depth = 0L) {
  stopifnot(
    "`git_pkg` must be a list with package_name, repo_url and commit." = is.list(
      git_pkg
    ) &&
      all(c("package_name", "repo_url", "commit") %in% names(git_pkg)),
    "`git_pkg$private` must be NULL or a logical scalar." = is.null(
      git_pkg$private
    ) ||
      (is.logical(git_pkg$private) && length(git_pkg$private) == 1L),
    "`.depth` must be a non-negative integer scalar." = is.numeric(.depth) &&
      length(.depth) == 1L &&
      .depth >= 0L,
    "Remote dependency recursion exceeded 10 levels." = .depth <= 10L
  )
  package_name <- git_pkg$package_name
  repo_url <- git_pkg$repo_url
  commit <- git_pkg$commit
  private <- if (is.null(git_pkg$private)) FALSE else git_pkg$private

  # For private repos with SSH URLs, convert to HTTPS for hash calculation
  # but keep original SSH URL for Nix expression generation
  if (isTRUE(private) && grepl("^git@", repo_url)) {
    # Convert git@github.com:user/repo.git to https://github.com/user/repo
    hash_url <- sub("^git@([^:]+):(.*)$", "https://\\1/\\2", repo_url)
    hash_url <- sub("\\.git$", "", hash_url)
  } else {
    hash_url <- repo_url
  }

  output <- nix_hash(hash_url, commit, ...)
  sri_hash <- output$sri_hash

  # If package has no remote dependencies
  imports <- output$deps$imports
  imports <- paste(c("", imports), collapse = "\n          ")

  remotes <- output$deps$remotes

  main_package_expression <- generate_git_nix_expression(
    package_name,
    repo_url,
    commit,
    sri_hash,
    imports,
    remotes,
    private
  )

  if (is.list(remotes) && length(remotes) == 0) {
    # if no remote dependencies

    output <- main_package_expression
  } else {
    # if there are remote dependencies, start over

    remote_packages_expressions <- fetchgits(
      remotes,
      ...,
      .depth = .depth + 1L
    )

    output <- paste0(
      remote_packages_expressions,
      main_package_expression,
      collapse = "\n"
    )
  }

  output
}

#' generate_git_nix_expression Generate Nix expression for fetchgit()
#' @param package_name A character, Git package name.
#' @param repo_url A character, Git repo url.
#' @param commit A character, Git commit.
#' @param sri_hash A character, hash of Git repo.
#' @param imports A list of packages, can be empty list
#' @param remotes A list of remotes dependencies, can be empty list
#' @param private Logical, if TRUE use builtins.fetchGit for private repos (uses SSH).
#'   When TRUE, requires SSH repo URLs and uses them with builtins.fetchGit; SSH URLs
#'   are temporarily converted to HTTPS only for hash calculation, while the Nix
#'   expression continues to use the original SSH URL and skips the sha256 requirement.
#' @return A character. Part of the Nix definition to download and build the R package
#' from the CRAN archives.
#' @export
generate_git_nix_expression <- function(
  package_name,
  repo_url,
  commit,
  sri_hash,
  imports,
  remotes = NULL,
  private = FALSE
) {
  stopifnot(
    "`package_name` must be a character scalar." = is.character(package_name) &&
      length(package_name) == 1L,
    "`repo_url` must be a character scalar." = is.character(repo_url) &&
      length(repo_url) == 1L,
    "`commit` must be a character scalar." = is.character(commit) &&
      length(commit) == 1L,
    "`sri_hash` must be a character scalar." = is.character(sri_hash) &&
      length(sri_hash) == 1L,
    "`imports` must be a character scalar." = is.character(imports) &&
      length(imports) == 1L,
    "`remotes` must be NULL or a list." = is.null(remotes) || is.list(remotes),
    "`private` must be a logical scalar." = is.logical(private) &&
      length(private) == 1L
  )
  # If there are remote dependencies, pass this string
  flag_remote_deps <- if (is.list(remotes) && length(remotes) == 0) {
    ""
  } else {
    # Extract package names
    remote_pkgs_names <- vapply(
      remotes,
      function(x) x$package_name,
      character(1)
    )
    paste0(" ++ [ ", paste0(remote_pkgs_names, collapse = " "), " ]")
  }

  # Generate Nix expression based on whether it's a private repo
  if (isTRUE(private)) {
    # For private repos, use builtins.fetchGit with SSH URL
    # Validate that SSH URL is provided
    if (grepl("^https://", repo_url)) {
      stop(
        "Private repositories require SSH URLs.\n",
        "Please provide the repository URL in SSH format (e.g., 'git@github.com:user/repo.git') ",
        "instead of HTTPS ('",
        repo_url,
        "').",
        call. = FALSE
      )
    }

    # Display warning about tradeoffs
    warning(
      "Package '",
      package_name,
      "' is configured as private and will use builtins.fetchGit.\n",
      "Tradeoffs:\n",
      "  - PRO: Works seamlessly with your SSH keys for private repositories\n",
      "  - CON: Cannot be cached in Nix binary caches (less reproducible)\n",
      "  - CON: Requires SSH keys to be available during evaluation\n",
      "  - CON: May not work in pure Nix evaluation mode or some CI/CD environments\n",
      "Consider making the repository public if you need reproducible builds in CI/CD.",
      call. = FALSE
    )

    sprintf(
      '
    %s = (pkgs.rPackages.buildRPackage {
      name = "%s";
      src = builtins.fetchGit {
        url = "%s";
        rev = "%s";
      };
      propagatedBuildInputs = builtins.attrValues {
        inherit (pkgs.rPackages) %s;
      }%s;
    });
',
      package_name,
      package_name,
      repo_url,
      commit,
      imports,
      flag_remote_deps
    )
  } else {
    # For public repos, use pkgs.fetchgit with sha256
    sprintf(
      '
    %s = (pkgs.rPackages.buildRPackage {
      name = "%s";
      src = pkgs.fetchgit {
        url = "%s";
        rev = "%s";
        sha256 = "%s";
      };
      propagatedBuildInputs = builtins.attrValues {
        inherit (pkgs.rPackages) %s;
      }%s;
    });
',
      package_name,
      package_name,
      repo_url,
      commit,
      sri_hash,
      imports,
      flag_remote_deps
    )
  }
}


#' fetchzip Downloads and installs an archived CRAN package
#' @param archive_pkg A character of the form `"dplyr@0.80"`
#' @param sri_hash Optional precomputed SRI hash; avoids hashing when supplied.
#' @return A character. The Nix definition to download and build the R package
#'   from CRAN.
#' @export
fetchzip <- function(archive_pkg, sri_hash = NULL) {
  stopifnot(
    "`archive_pkg` must be a character scalar of the form package@version." = is.character(
      archive_pkg
    ) &&
      length(archive_pkg) == 1L &&
      grepl("^[^@]+@[^@]+$", archive_pkg),
    "`sri_hash` must be NULL or a character scalar." = is.null(sri_hash) ||
      (is.character(sri_hash) && length(sri_hash) == 1L)
  )
  pkgs <- unlist(strsplit(archive_pkg, split = "@"))

  cran_archive_link <- paste0(
    "https://cran.r-project.org/src/contrib/Archive/",
    pkgs[1],
    "/",
    paste0(pkgs[1], "_", pkgs[2]),
    ".tar.gz"
  )

  package_name <- pkgs[1]
  repo_url <- cran_archive_link

  if (is.null(sri_hash)) {
    output <- nix_hash(repo_url, commit = NULL)
    sri_hash <- output$sri_hash
    imports <- output$deps$imports
    imports <- paste(c("", imports), collapse = "\n          ")
  } else {
    sri_hash <- sri_hash
    imports <- NULL
  }

  sprintf(
    '
    %s = (pkgs.rPackages.buildRPackage {
      name = \"%s\";
      src = pkgs.fetchzip {
       url = \"%s\";
       sha256 = \"%s\";
      };
      propagatedBuildInputs = builtins.attrValues {
        inherit (pkgs.rPackages) %s;
      };
    });
',
    package_name,
    package_name,
    repo_url,
    sri_hash,
    imports
  )
}


#' Removes Base Packages from List of Packages Dependencies
#' @param list_imports Atomic vector of packages
#' @importFrom stats na.omit
#' @return Atomic vector of packages without base packages
#' @export
remove_base <- function(list_imports) {
  stopifnot(
    "`list_imports` must be NULL or a character vector." = is.null(
      list_imports
    ) ||
      is.character(list_imports)
  )
  imports_nobase <- gsub(
    paste0(
      "(^base$)|(^compiler$)|(^datasets$)|(^grDevices$)|(^graphics$)|(^grid$)|",
      "(^methods$)|(^parallel$)|(^profile$)|(^splines$)|(^stats$)|",
      "(^stats4$)|(^tcltk$)|(^tools$)|(^translations$)|(^utils$)"
    ),
    NA_character_,
    list_imports
  )

  na.omit(imports_nobase)
}


#' Finds Dependencies of a Package from the DESCRIPTION File
#' @param path path to package
#' @param commit_date date of commit
#' @param ... Further arguments passed down to methods.
#' @importFrom utils untar
#' @return Atomic vector of packages
#' @export
get_imports <- function(path, commit_date, ...) {
  stopifnot(
    "`path` must be a character vector." = is.character(path)
  )
  tmpdir <- tempdir()

  tmp_dir <- tempfile(pattern = "file", tmpdir = tmpdir, fileext = "")
  if (!dir.exists(tmp_dir)) {
    dir.create(tmp_dir, recursive = TRUE)
  }

  # Some packages have a Description file in the testthat folder
  # (see jimhester/lookup) so we need to get rid of that
  path <- Filter(function(x) !grepl("testthat", x), path)

  # Is the path pointing to a tar.gz archive
  # or directly to a DESCRIPTION file?
  if (grepl("\\.tar\\.gz", path)) {
    untar(path, exdir = tmp_dir)
    paths <- list.files(tmp_dir, full.names = TRUE, recursive = TRUE)
    desc_path <- grep("DESCRIPTION", paths, value = TRUE)
  } else if (grepl("DESCRIPTION", path)) {
    desc_path <- path
  } else {
    stop(
      "Path is neither a .tar.gz archive, nor pointing to a DESCRIPTION file directly."
    )
  }

  columns_of_interest <- c("Depends", "Imports", "LinkingTo")

  imports_df <- as.data.frame(read.dcf(desc_path))

  existing_columns <- intersect(columns_of_interest, colnames(imports_df))

  imports <- imports_df[, existing_columns, drop = FALSE]

  existing_remotes <- intersect("Remotes", colnames(imports_df))

  if (!identical(existing_remotes, character(0))) {
    remotes <- imports_df[, existing_remotes, drop = FALSE]
    # remotes are of the form username/packagename
    remotes <- gsub("\n", "", x = unlist(strsplit(remotes$Remotes, ",")))
    # Remove PR if present because this is difficult to handle
    remotes <- sub("#.*$", "", remotes)
    # Remove `github::`, see: https://github.com/microbiome/miaViz/blob/fdb4ded0dbb36aead1be2d5e60b626c9f0c94ae8/DESCRIPTION#L77 for an example
    remotes <- gsub("github::", "", remotes)
    remotes <- gsub("gitlab::", "", remotes)
    # Only keep part after @ if it is a commit sha(7-40 hex chars)
    remotes <- unname(vapply(
      remotes,
      function(x) {
        parts <- strsplit(x, "@")[[1]]
        if (length(parts) == 1) {
          return(parts[1])
        }
        ref <- parts[2]
        if (grepl("^[0-9a-f]{7,40}$", ref)) {
          return(x)
        }
        return(parts[1])
      },
      character(1)
    ))

    # Process remotes - handle both short format (username/repo) and full URLs
    urls <- vapply(
      remotes,
      normalize_git_url,
      character(1)
    )

    # Extract package names and refs from remotes
    remote_pkgs_names_and_refs <- lapply(remotes, function(remote) {
      # Remove URL prefix if present
      if (grepl("^https://", remote)) {
        # Extract username/repo part from URL
        remote <- sub("^https://[^/]+/", "", remote)
      }
      # Now split by / to get the repo name
      parts <- strsplit(remote, "/")[[1]]
      if (length(parts) >= 2) {
        # Get the last part (repo name, potentially with @commit)
        repo_and_ref <- parts[length(parts)]
        # Split by @ to separate name and ref
        name_ref <- strsplit(repo_and_ref, "@")[[1]]
        return(list(name_ref))
      } else {
        return(list(parts))
      }
    })

    # Get package names
    remote_pkgs_names <- vapply(
      remote_pkgs_names_and_refs,
      function(x) x[[1]][1],
      character(1)
    )

    # Check which packages are already in cache to avoid unnecessary warnings
    cache_file <- get_cache_file()
    cache <- readRDS(cache_file)

    # Filter out packages already seen
    packages_to_resolve <- !remote_pkgs_names %in% cache$seen_packages

    # try to get commit hash for each package if not already provided and not in cache
    remote_pkgs_refs <- lapply(
      seq_along(remote_pkgs_names_and_refs),
      function(i) {
        if (packages_to_resolve[i]) {
          resolve_package_commit(
            remote_pkgs_names_and_refs[[i]][[1]],
            commit_date,
            remotes,
            ...
          )
        } else {
          # Package already processed - we still need to include it in remotes
          # so it gets added to propagatedBuildInputs with ++ [ pkg_name ]
          # Use empty string as placeholder since commit isn't used for this purpose
          ""
        }
      }
    )

    # Build remote_pkgs list (keep all packages, including cached ones)
    remote_pkgs <- lapply(seq_along(remote_pkgs_names), function(i) {
      list(
        "package_name" = remote_pkgs_names[i],
        "repo_url" = urls[i],
        "commit" = remote_pkgs_refs[[i]]
      )
    })
  } else {
    remote_pkgs_names <- character(0)
    remote_pkgs <- list()
  }

  if (!is.null(imports) && length(imports) > 0) {
    output <- unname(trimws(unlist(strsplit(unlist(imports), split = ","))))
  } else {
    output <- character(0)
  }

  # Remove minimum package versions, e.g. 'pkg (>= 1.0.0)', and drop R itself,
  # which may be listed in 'Depends' with or without a version spec
  output <- Filter(function(x) x != "R", trimws(gsub("\\(.*?\\)", "", output)))

  # Get imports from NAMESPACE
  namespace_path <- gsub("DESCRIPTION", "NAMESPACE", desc_path)
  namespace_raw <- readLines(namespace_path)
  # Keep only lines that start with "import(" or "importFrom("
  namespace_imports <- grep(
    "^(import|importFrom)\\(",
    namespace_raw,
    value = TRUE
  )

  if (length(namespace_imports) > 0) {
    # Extract the package name (first argument inside parentheses)
    namespace_imports_pkgs <- sub(
      # capture word or quoted string before first comma or closing paren
      '^import(?:From)?\\(([^,\\)]+).*',
      '\\1',
      namespace_imports
    )
    # Remove quotes, which is sometimes necessary
    # example: https://github.com/cran/AER/blob/master/NAMESPACE
    namespace_imports_pkgs <- gsub("[\"']", "", namespace_imports_pkgs)
    namespace_imports_pkgs <- unique(namespace_imports_pkgs)
    # combine imports from DESCRIPTION and NAMESPACE
    output <- union(output, namespace_imports_pkgs)
  }

  output <- remove_base(unique(output))

  output <- gsub("\\.", "_", output)

  # Remote packages are included in imports, so we need
  # remove remotes from imports
  # Also convert remote package names to underscores to match
  remote_pkgs_names_underscore <- gsub("\\.", "_", remote_pkgs_names)
  output_imports <- setdiff(output, remote_pkgs_names_underscore)

  list(
    "package" = imports_df$Package,
    "imports" = output_imports,
    "remotes" = remote_pkgs
  )
}


#' fetchlocal Installs a local R package
#' @param local_pkg A list of local package names ('.tar.gz' archives) to
#' install. These packages need to be in the same folder as the generated
#' `default.nix` file.
#' @importFrom utils tail
#' @return A character. The Nix definition to build the R package from local sources.
#' @export
fetchlocal <- function(local_pkg) {
  stopifnot(
    "`local_pkg` must be a character scalar path." = is.character(local_pkg) &&
      length(local_pkg) == 1L
  )
  its_imports <- get_imports(local_pkg)$imports

  its_imports <- paste(c("", its_imports), collapse = "\n          ")

  # Remove rest of path from name first (parent directories may contain "_")
  package_name <- basename(local_pkg)

  # Remove package version from name
  package_name <- unlist(strsplit(package_name, split = "_"))[1]

  sprintf(
    '
  (pkgs.rPackages.buildRPackage {
    name = \"%s\";
    src = ./%s;
    propagatedBuildInputs = builtins.attrValues {
     inherit (pkgs.rPackages) %s;
    };
  })
',
    package_name,
    local_pkg,
    its_imports
  )
}

#' fetchlocals Installs a local R package
#' @param local_r_pkgs Either a list of paths to local packages, or a path to a
#' single package
#' @return A character. The Nix definition to build the local R packages from
#' local sources.
#' @export
fetchlocals <- function(local_r_pkgs) {
  stopifnot(
    "`local_r_pkgs` must be a character vector." = is.character(local_r_pkgs) &&
      length(local_r_pkgs) >= 1L
  )
  paths_exist <- file.exists(local_r_pkgs)

  if (!all(paths_exist)) {
    stop(
      paste0(
        "local_r_pkgs: The following paths are incorrect:\n",
        paste(local_r_pkgs[!paths_exist], collapse = "\n")
      )
    )
  } else if (length(local_r_pkgs) == 1) {
    fetchlocal(local_r_pkgs)
  } else {
    paste(lapply(sort(local_r_pkgs), fetchlocal), collapse = "\n")
  }
}


#' fetchgits Downloads and installs packages hosted on Git. Wraps `fetchgit()`
#' to handle multiple packages
#' @param git_pkgs A list of three elements: "package_name", the name of the
#' package, "repo_url", the repository's url and "commit", the commit hash of
#' interest. This argument can also be a list of lists of these three elements,
#' or NULL when there are no Git packages.
#' @param ... Further arguments passed down to methods.
#' @param .depth Integer recursion depth for remote dependency resolution.
#' @return A character. The Nix definition to download and build the R package
#' from GitHub.
#' @export
fetchgits <- function(git_pkgs, ..., .depth = 0L) {
  stopifnot(
    "`git_pkgs` must be NULL or a list." = is.null(git_pkgs) ||
      is.list(git_pkgs),
    "`.depth` must be a non-negative integer scalar." = is.numeric(.depth) &&
      length(.depth) == 1L &&
      .depth >= 0L,
    "Remote dependency recursion exceeded 10 levels." = .depth <= 10L
  )
  # No git packages means no cache read or fetch work; an empty expression lets
  # callers combine it with archive package definitions.
  if (is.null(git_pkgs) || length(git_pkgs) == 0L) {
    return("")
  }
  # Check if ignore_remotes_cache was passed
  # If not passed, ignore_remotes_cache is FALSE
  args <- list(...)
  ignore_remotes_cache <- if (!is.null(args$ignore_remotes_cache)) {
    args$ignore_remotes_cache
  } else {
    FALSE
  }

  if (!ignore_remotes_cache) {
    cache_file <- get_cache_file()
    cache <- readRDS(cache_file)
    if (!all(vapply(git_pkgs, is.list, logical(1)))) {
      if (git_pkgs$package_name %in% cache$seen_packages) {
        return("")
      }
      cache$seen_packages <- c(cache$seen_packages, git_pkgs$package_name)
      saveRDS(cache, cache_file)
      fetchgit(git_pkgs, ..., .depth = .depth)
    } else if (all(vapply(git_pkgs, is.list, logical(1)))) {
      # Re-order list of git packages by "package name"
      git_pkgs <- git_pkgs[order(vapply(
        git_pkgs,
        "[[",
        character(1),
        "package_name"
      ))]
      # Filter out already processed packages
      git_pkgs <- git_pkgs[
        !vapply(
          git_pkgs,
          function(x) x$package_name %in% cache$seen_packages,
          logical(1)
        )
      ]

      cache$seen_packages <- c(
        cache$seen_packages,
        vapply(git_pkgs, "[[", character(1), "package_name")
      )

      saveRDS(cache, cache_file)
      paste(
        lapply(
          git_pkgs,
          function(pkg) fetchgit(pkg, ..., .depth = .depth)
        ),
        collapse = "\n"
      )
    } else {
      stop(
        "There is something wrong with the input. Make sure it is either a list of three elements ",
        "'package_name', 'repo_url' and 'commit', or a list of lists with these three elements"
      )
    }
  } else {
    # When ignoring cache, process all packages without checking cache
    if (!all(vapply(git_pkgs, is.list, logical(1)))) {
      fetchgit(git_pkgs, ..., .depth = .depth)
    } else if (all(vapply(git_pkgs, is.list, logical(1)))) {
      git_pkgs <- git_pkgs[order(vapply(
        git_pkgs,
        "[[",
        character(1),
        "package_name"
      ))]
      paste(
        lapply(git_pkgs, fetchgit, ..., .depth = .depth),
        collapse = "\n"
      )
    } else {
      stop(
        "There is something wrong with the input. Make sure it is either a list of three elements ",
        "'package_name', 'repo_url' and 'commit', or a list of lists with these three elements"
      )
    }
  }
}

#' fetchzips Downloads and installs packages hosted in the CRAN archives. Wraps
#' `fetchzip()` to handle multiple packages.
#' @param archive_pkgs A character, or an atomic vector of characters.
#' @return A character. The Nix definition to download and build the R package
#' from the CRAN archives.
#' @export
fetchzips <- function(archive_pkgs) {
  stopifnot(
    "`archive_pkgs` must be NULL or a character vector." = is.null(
      archive_pkgs
    ) ||
      is.character(archive_pkgs)
  )
  if (is.null(archive_pkgs)) {
    "" # Empty character in case the user doesn't need any packages from the CRAN archives.
  } else if (length(archive_pkgs) == 1) {
    fetchzip(archive_pkgs)
  } else if (length(archive_pkgs) > 1) {
    paste(lapply(sort(archive_pkgs), fetchzip), collapse = "\n")
  } else {
    stop(
      "There is something wrong with the input. Make sure it is either",
      "a single package name, or an atomic vector of package names, for",
      "example, `c('dplyr@0.8.0', 'tidyr@1.0.0')`."
    )
  }
}

#' fetchpkgs Downloads and installs packages from CRAN archives or GitHub
#' @param git_pkgs List of Git packages with name, url and commit
#' @param archive_pkgs Vector of CRAN archive package names
#' @param ... Further arguments passed down to methods.
#' @return Nix definition string for building the packages
#' @export
fetchpkgs <- function(git_pkgs, archive_pkgs, ...) {
  stopifnot(
    "`git_pkgs` must be NULL or a list." = is.null(git_pkgs) ||
      is.list(git_pkgs),
    "`archive_pkgs` must be NULL or a character vector." = is.null(
      archive_pkgs
    ) ||
      is.character(archive_pkgs)
  )
  args <- list(...)
  ignore_remotes_cache <- if (!is.null(args$ignore_remotes_cache)) {
    args$ignore_remotes_cache
  } else {
    FALSE
  }

  # Initialize cache if git packages are present and not ignoring cache
  if (!is.null(git_pkgs) && !ignore_remotes_cache) {
    cache_file <- get_cache_file()
    on.exit(unlink(cache_file))
  }

  # Combine git and archive package definitions
  paste(
    fetchgits(git_pkgs, ...),
    fetchzips(archive_pkgs),
    collapse = "\n"
  )
}


#' Fetch a Package from a Git Repository
#' @param repo The repository (e.g. "r-lib/usethis" or "owner/repo")
#' @param commit_sha The commit hash of interest
#' @param platform Platform type: "github", "gitlab", or "git" (Forgejo/Gitea)
#' @param base_url Base URL for the Git platform (only for platform="git")
#' @return A character. The date of the commit.
#' @importFrom curl new_handle handle_setheaders curl_fetch_memory
#' @importFrom jsonlite fromJSON
#' @export
get_commit_date <- function(
  repo,
  commit_sha,
  platform = "github",
  base_url = NULL
) {
  stopifnot(
    "`repo` must be a character scalar." = is.character(repo) &&
      length(repo) == 1L,
    "`commit_sha` must be a character scalar." = is.character(commit_sha) &&
      length(commit_sha) == 1L,
    "`platform` must be a character scalar." = is.character(platform) &&
      length(platform) == 1L,
    "`base_url` must be NULL or a character scalar." = is.null(base_url) ||
      (is.character(base_url) && length(base_url) == 1L)
  )
  # Construct API URL based on platform
  if (platform == "github") {
    url <- paste0(
      "https://api.github.com/repos/",
      repo,
      "/commits/",
      commit_sha
    )
  } else if (platform == "gitlab") {
    # GitLab API uses project ID or URL-encoded path
    url <- paste0(
      "https://gitlab.com/api/v4/projects/",
      utils::URLencode(repo, reserved = TRUE),
      "/repository/commits/",
      commit_sha
    )
  } else if (platform == "git") {
    # Forgejo/Gitea API
    if (is.null(base_url)) {
      stop("base_url is required for platform='git'", call. = FALSE)
    }
    url <- paste0(base_url, "/api/v1/repos/", repo, "/git/commits/", commit_sha)
  } else {
    stop("Unsupported platform: ", platform, call. = FALSE)
  }

  h <- new_handle()

  # Only use GitHub token for GitHub
  if (platform == "github") {
    check_github_pat(h, repo)
  }

  tryCatch(
    {
      response <- curl_fetch_memory(url, handle = h)
      if (response$status_code != 200) {
        stop("API request failed with status code: ", response$status_code)
      }
      commit_data <- fromJSON(rawToChar(response$content))

      # Extract date based on platform-specific response structure
      if (platform == "github") {
        if (is.null(commit_data$commit$committer$date)) {
          stop("Invalid response format: missing commit date")
        }
        commit_data$commit$committer$date
      } else if (platform == "gitlab") {
        if (is.null(commit_data$committed_date)) {
          stop("Invalid response format: missing commit date")
        }
        commit_data$committed_date
      } else if (platform == "git") {
        # Forgejo/Gitea response structure
        if (!is.null(commit_data$committer$date)) {
          commit_data$committer$date
        } else if (!is.null(commit_data$created)) {
          commit_data$created
        } else {
          stop("Invalid response format: missing commit date")
        }
      }
    },
    error = function(e) {
      message(
        paste0(
          "Failed to get commit date from <<< ",
          repo,
          " >>> : ",
          e$message,
          ".\nFalling back to <<< ",
          Sys.Date(),
          " >>>.\n"
        )
      )
      return(Sys.Date())
    }
  )
}

#' download_all_commits Downloads commits (maximum 1000) from a GitHub repository
#' @param repo The GitHub repository (e.g. "r-lib/usethis")
#' @param date The target date to find the closest commit
#' @return A data frame with commit SHAs and dates
#' @importFrom curl handle_setheaders curl_fetch_memory
#' @importFrom jsonlite fromJSON
#' @export
download_all_commits <- function(repo, date) {
  stopifnot(
    "`repo` must be a character scalar." = is.character(repo) &&
      length(repo) == 1L
  )
  if (!missing(date)) {
    stopifnot(
      "`date` must be a character scalar." = is.character(date) &&
        length(date) == 1L
    )
  }
  base_url <- paste0("https://api.github.com/repos/", repo, "/commits")
  h <- new_handle()

  check_github_pat(h, repo, context = "downloading commits")
  # Limit to 10 pages of 100 commits each, so 1000 commits in total
  per_page <- 100
  max_pages <- 30
  max_commits <- per_page * max_pages

  # Pre-allocate results data frame
  all_commits <- data.frame(
    sha = character(max_commits),
    date = as.POSIXct(rep(NA, max_commits))
  )
  commit_count <- 0

  for (page in 1:max_pages) {
    url <- paste0(base_url, "?per_page=", per_page, "&page=", page)

    tryCatch(
      {
        response <- curl_fetch_memory(url, handle = h)
        if (response$status_code != 200) {
          stop("API request failed with status code: ", response$status_code)
        }

        commits <- fromJSON(rawToChar(response$content))
        if (!is.list(commits) || length(commits) == 0) {
          break
        }

        # if no commits are found, break the loop
        n_commits <- length(commits$sha)
        if (n_commits == 0) {
          break
        }

        idx <- (commit_count + 1):(commit_count + n_commits)
        all_commits$sha[idx] <- commits$sha
        all_commits$date[idx] <- as.POSIXct(
          commits$commit$committer$date,
          format = "%Y-%m-%dT%H:%M:%OSZ"
        )

        commit_count <- commit_count + n_commits

        # if the date of the last commit is before the target date, break the loop
        if (min(all_commits$date, na.rm = TRUE) < date) break
      },
      error = function(e) {
        stop("Failed to download commit data: ", e$message)
      }
    )
  }

  # Return only the rows with actual data
  all_commits[1:commit_count, ]
}

#' get_closest_commit Finds the closest commit to a specific date
#' @param commits_df A data frame with commit SHAs and dates
#' @param target_date The target date to find the closest commit
#' @return A data frame with the closest commit SHA and date
#' @export
get_closest_commit <- function(commits_df, target_date) {
  stopifnot(
    "`commits_df` must be a data frame." = is.data.frame(commits_df),
    "`target_date` must be a character scalar." = is.character(target_date) &&
      length(target_date) == 1L
  )
  # Convert target_date to POSIXct format
  target_date <- as.POSIXct(target_date, format = "%Y-%m-%dT%H:%M:%OSZ")

  # Filter commits before or on the target date
  filtered_commits <- commits_df[commits_df$date <= target_date, ]

  # If no commits found, raise an error
  if (nrow(filtered_commits) == 0) {
    stop("No commits found before or on the target date.")
  }

  # Find the closest commit by selecting the maximum date
  closest_commit <- filtered_commits[which.max(filtered_commits$date), ]
  return(closest_commit)
}

#' resolve_package_commit Resolves the commit SHA for a package based on a date
#' @param remote_pkg_name_and_ref A list containing the package name and
#'   optionally a ref
#' @param date The target date to find the closest commit
#' @param remotes A character vector of remotes
#' @param ... Further arguments passed down to methods.
#' @return A character. The commit SHA of the closest commit to the target date
#'   or "HEAD" if API fails
#' @importFrom stats setNames
#' @export
resolve_package_commit <- function(
  remote_pkg_name_and_ref,
  date,
  remotes,
  ...
) {
  pkg_name <- remote_pkg_name_and_ref[[1]]

  # Check session-level in-memory commit cache
  mem_cache <- getOption("rix.commit_cache")
  if (
    !is.null(mem_cache) && !is.null(pkg_name) && pkg_name %in% names(mem_cache)
  ) {
    return(unname(mem_cache[pkg_name]))
  }

  # Check if ignore_remotes_cache was passed, otherwise set to FALSE
  args <- list(...)
  ignore_remotes_cache <- if (!is.null(args$ignore_remotes_cache)) {
    args$ignore_remotes_cache
  } else {
    FALSE
  }

  # Check if package is already in file-based cache
  if (!ignore_remotes_cache) {
    cache_file <- get_cache_file()
    cache <- readRDS(cache_file)
    pkg_matches <- grep(paste0("^", pkg_name, "@"), cache$commit_cache)

    # Return commit from file cache if found, and populate in-memory cache
    if (length(pkg_matches) > 0) {
      mem_commit <- unname(cache$commit_cache[pkg_matches[1]])
      mem_cache <- getOption("rix.commit_cache", character(0))
      options(rix.commit_cache = c(mem_cache, setNames(mem_commit, pkg_name)))
      return(mem_commit)
    }
  }
  # Store package name and ref in cache key if ref (commit-sha) is provided
  # otherwise set to NULL
  # example: package_name@commit_sha, e.g., schex@031320d was earlier split
  # into a list of two elements: `package_name` and `commit_sha, e.g., `schex`, `031320d`
  # and is now stored in `cache_key` as `schex@031320d` for caching
  if (!ignore_remotes_cache) {
    cache_key <- if (length(remote_pkg_name_and_ref) == 2) {
      paste0(pkg_name, "@", remote_pkg_name_and_ref[[2]])
    } else {
      NULL
    }
  }

  # If ref (commit hash, e.g. `031320d`) is provided, use it
  commit <- if (length(remote_pkg_name_and_ref) == 2) {
    remote_pkg_name_and_ref[[2]]
  } else if (length(remote_pkg_name_and_ref) == 1) {
    # For packages without ref, try to find closest one by date
    # fallback to HEAD if API fails
    tryCatch(
      {
        remotes_fetch <- remotes[grepl(remote_pkg_name_and_ref, remotes)]
        all_commits <- download_all_commits(remotes_fetch, date)
        closest_commit <- get_closest_commit(all_commits, date)
        commit <- closest_commit$sha
        cache_key <- paste0(pkg_name, "@", commit)
        commit
      },
      error = function(e) {
        message(paste0(
          "Failed to get closest commit for ",
          remotes_fetch,
          ": ",
          e$message,
          ".\nFalling back to <<< HEAD >>>\n"
        ))
        "HEAD"
      }
    )
  } else {
    stop("remote_pkg_name_and_ref must be a list of length 1 or 2")
  }
  # If not ignoring cache, Update cache with new cache_key (e.g. `schex@031320d`)
  if (!ignore_remotes_cache) {
    cache$commit_cache <- c(cache$commit_cache, cache_key)
    saveRDS(cache, cache_file)
  }

  # Update session-level in-memory cache
  if (!is.null(commit) && nzchar(commit)) {
    mem_cache <- getOption("rix.commit_cache", character(0))
    options(rix.commit_cache = c(mem_cache, setNames(commit, pkg_name)))
  }

  return(commit)
}

#' Get Shared Cache File Path
#' @return Path to shared cache file
#' @export
get_cache_file <- function() {
  cache_file <- file.path(tempdir(), "package_cache.rds")
  if (!file.exists(cache_file)) {
    saveRDS(
      list(
        "seen_packages" = character(0),
        "commit_cache" = character(0)
      ),
      cache_file
    )
  }
  return(cache_file)
}

#' fetch_py_git Downloads and installs a Python package hosted on Git
#' @param git_pkg A list with package_name, repo_url, commit.
#' @param py_ver_attr String, e.g. "python312Packages".
#' @param ... Further arguments passed down to methods.
#' @return A character string with the Python package Nix expression.
#' @export
fetch_py_git <- function(git_pkg, py_ver_attr, ...) {
  stopifnot(
    "`git_pkg` must be a list with package_name, repo_url and commit." = is.list(
      git_pkg
    ) &&
      all(c("package_name", "repo_url", "commit") %in% names(git_pkg)),
    "`py_ver_attr` must be a character scalar." = is.character(py_ver_attr) &&
      length(py_ver_attr) == 1L
  )
  package_name <- git_pkg$package_name
  repo_url <- git_pkg$repo_url
  commit <- git_pkg$commit
  private <- if (is.null(git_pkg$private)) FALSE else git_pkg$private

  # For private repos with SSH URLs, convert to HTTPS for hash calculation
  # but keep original SSH URL for Nix expression generation
  if (isTRUE(private) && grepl("^git@", repo_url)) {
    # Convert git@github.com:user/repo.git to https://github.com/user/repo
    hash_url <- sub("^git@([^:]+):(.*)$", "https://\\1/\\2", repo_url)
    hash_url <- sub("\\.git$", "", hash_url)
  } else {
    hash_url <- repo_url
  }

  output <- nix_hash(hash_url, commit, is_python = TRUE, ...)
  sri_hash <- output$sri_hash

  propagated_inputs <- generate_py_propagated_inputs(
    output$deps$imports,
    py_ver_attr
  )

  pkg_attr <- gsub("[^a-zA-Z0-9]", "_", package_name)

  # Generate Nix expression based on whether it's a private repo
  if (isTRUE(private)) {
    # For private repos, use builtins.fetchGit with SSH URL
    # Validate that SSH URL is provided
    if (grepl("^https://", repo_url)) {
      stop(
        "Private repositories require SSH URLs.\n",
        "Please provide the repository URL in SSH format (e.g., 'git@github.com:user/repo.git') ",
        "instead of HTTPS ('",
        repo_url,
        "').",
        call. = FALSE
      )
    }

    # Display warning about tradeoffs
    warning(
      "Python package '",
      package_name,
      "' is configured as private and will use builtins.fetchGit.\n",
      "Tradeoffs:\n",
      "  - PRO: Works seamlessly with your SSH keys for private repositories\n",
      "  - CON: Cannot be cached in Nix binary caches (less reproducible)\n",
      "  - CON: Requires SSH keys to be available during evaluation\n",
      "  - CON: May not work in pure Nix evaluation mode or some CI/CD environments\n",
      "Consider making the repository public if you need reproducible builds in CI/CD.",
      call. = FALSE
    )

    sprintf(
      '
    %s = (pkgs.%s.buildPythonPackage {
      pname = "%s";
      version = "%s-git";
      src = builtins.fetchGit {
        url = "%s";
        rev = "%s";
      };
      pyproject = true;
      build-system = [ pkgs.%s.setuptools ];
      doCheck = false;
      %s
    });
',
      pkg_attr,
      py_ver_attr,
      package_name,
      substring(commit, 1, 7),
      repo_url,
      commit,
      py_ver_attr,
      sprintf(propagated_inputs, py_ver_attr)
    )
  } else {
    # For public repos, use pkgs.fetchgit with sha256
    sprintf(
      '
    %s = (pkgs.%s.buildPythonPackage {
      pname = "%s";
      version = "%s-git";
      src = pkgs.fetchgit {
        url = "%s";
        rev = "%s";
        sha256 = "%s";
      };
      pyproject = true;
      build-system = [ pkgs.%s.setuptools ];
      doCheck = false;
      %s
    });
',
      pkg_attr,
      py_ver_attr,
      package_name,
      substring(commit, 1, 7),
      repo_url,
      commit,
      sri_hash,
      py_ver_attr,
      sprintf(propagated_inputs, py_ver_attr)
    )
  }
}

#' fetch_py_gits
#' @param git_pkgs A list of Python Git package lists, or one package list.
#' @param py_ver_attr String, e.g. "python312Packages".
#' @param ... Further arguments passed down to methods.
#' @return A character string with Python Git package expressions.
#' @export
fetch_py_gits <- function(git_pkgs, py_ver_attr, ...) {
  stopifnot(
    "`git_pkgs` must be NULL or a list." = is.null(git_pkgs) ||
      is.list(git_pkgs),
    "`py_ver_attr` must be a character scalar." = is.character(py_ver_attr) &&
      length(py_ver_attr) == 1L
  )
  if (is.null(git_pkgs)) {
    return("")
  }

  # normalize to list of lists if needed
  if (!all(vapply(git_pkgs, is.list, logical(1)))) {
    git_pkgs <- list(git_pkgs)
  }

  paste(
    lapply(git_pkgs, function(pkg) fetch_py_git(pkg, py_ver_attr, ...)),
    collapse = "\n"
  )
}

#' fetch_pypi
#' @param pkg_descriptor A character scalar "name" or "name@version".
#' @param py_ver_attr String, e.g. "python312Packages".
#' @param ... Further arguments passed down to methods.
#' @return A character string with the Python package Nix expression.
#' @export
fetch_pypi <- function(pkg_descriptor, py_ver_attr, ...) {
  stopifnot(
    "`pkg_descriptor` must be a character scalar." = is.character(
      pkg_descriptor
    ) &&
      length(pkg_descriptor) == 1L,
    "`py_ver_attr` must be a character scalar." = is.character(py_ver_attr) &&
      length(py_ver_attr) == 1L
  )
  # Parse pkg_descriptor "name" or "name@version"
  pkg_parts <- parse_pkg_name_version(pkg_descriptor)
  pname <- pkg_parts$name
  version <- pkg_parts$version

  # Get metadata from PyPI
  meta <- get_pypi_meta(pname, version)
  real_version <- meta$version
  url <- meta$url

  # We use hash_url from nix_hash.R. It returns SRI (NAR) hash.
  # So we use fetchzip.
  output <- hash_url(url, is_python = TRUE)
  sri_hash <- output$sri_hash

  propagated_inputs <- generate_py_propagated_inputs(
    output$deps$imports,
    py_ver_attr
  )

  pkg_attr <- gsub("[^a-zA-Z0-9]", "_", pname)

  sprintf(
    '
    %s = (pkgs.%s.buildPythonPackage {
      pname = "%s";
      version = "%s";
      src = pkgs.fetchzip {
        url = "%s";
        sha256 = "%s";
      };
      pyproject = true;
      build-system = [ pkgs.%s.setuptools ];
      doCheck = false;
      %s
    });
',
    pkg_attr,
    py_ver_attr,
    pname,
    real_version,
    url,
    sri_hash,
    py_ver_attr,
    sprintf(propagated_inputs, py_ver_attr)
  )
}

#' fetch_pypis
#' @param pypi_pkgs A character vector of PyPI package descriptors.
#' @param py_ver_attr String, e.g. "python312Packages".
#' @param ... Further arguments passed down to methods.
#' @return A character string with PyPI package expressions.
#' @export
fetch_pypis <- function(pypi_pkgs, py_ver_attr, ...) {
  stopifnot(
    "`pypi_pkgs` must be NULL or a character vector." = is.null(pypi_pkgs) ||
      is.character(pypi_pkgs),
    "`py_ver_attr` must be a character scalar." = is.character(py_ver_attr) &&
      length(py_ver_attr) == 1L
  )
  if (is.null(pypi_pkgs)) {
    return("")
  }
  paste(
    lapply(pypi_pkgs, function(pkg) fetch_pypi(pkg, py_ver_attr, ...)),
    collapse = "\n"
  )
}

#' get_pypi_meta
#' @param pname Character scalar with the PyPI package name.
#' @param version Character scalar with the version or "latest".
#' @importFrom jsonlite fromJSON
#' @export
get_pypi_meta <- function(pname, version) {
  stopifnot(
    "`pname` must be a character scalar." = is.character(pname) &&
      length(pname) == 1L,
    "`version` must be a character scalar." = is.character(version) &&
      length(version) == 1L
  )
  base_url <- sprintf("https://pypi.org/pypi/%s/json", pname)
  resp <- tryCatch(
    jsonlite::fromJSON(base_url),
    error = function(e) {
      stop(paste("Failed to fetch metadata for", pname, "from PyPI"))
    }
  )

  if (version == "latest") {
    version <- resp$info$version
  }

  releases <- resp$releases[[version]]
  if (is.null(releases)) {
    stop(paste("Version", version, "not found on PyPI for package", pname))
  }

  # Find sdist
  if (is.data.frame(releases)) {
    sdist <- releases[releases$packagetype == "sdist", ]
    if (nrow(sdist) == 0) {
      stop(paste(
        "No source distribution (sdist) found for",
        pname,
        "version",
        version
      ))
    }
    url <- sdist$url[1]
  } else {
    # Fallback if jsonlite didn't simplify to data frame
    sdist <- Filter(function(x) x$packagetype == "sdist", releases)
    if (length(sdist) == 0) {
      stop(paste(
        "No source distribution (sdist) found for",
        pname,
        "version",
        version
      ))
    }
    url <- sdist[[1]]$url
  }

  list(version = version, url = url)
}

#' Normalize Git URL
#' @param remote A character, short format "username/repo" or full URL
#' @return A character, full URL
#' @export
normalize_git_url <- function(remote) {
  stopifnot(
    "`remote` must be a character scalar." = is.character(remote) &&
      length(remote) == 1L
  )
  # Check if this is already a full URL
  if (grepl("^https://", remote)) {
    # Extract the URL without the @commit part
    url_parts <- strsplit(remote, "@")[[1]]
    return(url_parts[1])
  } else {
    # Short format like "username/repo" - assume GitHub
    parts <- strsplit(remote, "@")[[1]]
    return(paste0("https://github.com/", parts[1]))
  }
}

#' Parse Package Name and Version
#' @param pkg_string A character, "name" or "name@version"
#' @return A list with "name" and "version"
#' @export
parse_pkg_name_version <- function(pkg_string) {
  stopifnot(
    "`pkg_string` must be a character scalar." = is.character(pkg_string) &&
      length(pkg_string) == 1L
  )
  parts <- strsplit(pkg_string, "@")[[1]]
  list(
    name = parts[1],
    version = if (length(parts) > 1) parts[2] else "latest"
  )
}

#' Check for GitHub PAT and set header if available
#' @param h A curl handle
#' @param repo A character, the repository name
#' @param context A character, the context for the message
#' @export
check_github_pat <- function(
  h,
  repo,
  context = "fetching the commit date from GitHub"
) {
  stopifnot(
    "`repo` must be a character scalar." = is.character(repo) &&
      length(repo) == 1L,
    "`context` must be a character scalar." = is.character(context) &&
      length(context) == 1L
  )
  token <- Sys.getenv("GITHUB_PAT")

  if (nzchar(token)) {
    curl::handle_setheaders(h, Authorization = paste("token", token))
  } else {
    message(
      paste0(
        "When ",
        context,
        " from <<< ",
        repo,
        " >>>, no GitHub Personal Access Token found.\nPlease set GITHUB_PAT in your environment.\nFalling back to unauthenticated API request.\n"
      )
    )
  }
}

#' Generate propagatedBuildInputs for Python packages
#' @param imports A character vector of imports
#' @param py_ver_attr A character, the Python version attribute
#' @return A character, the Nix expression for propagatedBuildInputs
#' @export
generate_py_propagated_inputs <- function(imports, py_ver_attr) {
  stopifnot(
    "`imports` must be NULL or character." = is.null(imports) ||
      is.character(imports),
    "`py_ver_attr` must be a character scalar." = is.character(py_ver_attr) &&
      length(py_ver_attr) == 1L
  )
  if (!is.null(imports) && length(imports) > 0 && any(imports != "")) {
    # filter out empty strings
    imports <- imports[imports != ""]
    imports_string <- paste(imports, collapse = " ")
    sprintf(
      "propagatedBuildInputs = builtins.attrValues {\n        inherit (pkgs.%s) %s;\n      };",
      py_ver_attr,
      imports_string
    )
  } else {
    "propagatedBuildInputs = [ ];"
  }
}

#' Return the SRI Hash of a Path Using `nix hash path --sri path` if Nix Is
#' available locally
#' @param repo_url URL to Git repository
#' @param commit Commit hash (SHA-1)
#' @param ... Further arguments passed down to methods.
#' @return list with following elements:
#' - `sri_hash`: string with SRI hash of the NAR serialization of a GitHub repo
#'      at a given deterministic git commit ID (SHA-1)
#' - `deps`: list with three elements: 'package', its 'imports' and its 'remotes'
#' @export
nix_hash <- function(repo_url, commit, ...) {
  stopifnot(
    "`repo_url` must be a character scalar." = is.character(repo_url) &&
      length(repo_url) == 1L,
    "`commit` must be NULL or a character scalar." = is.null(commit) ||
      (is.character(commit) && length(commit) == 1L)
  )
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
#' @export
get_git_regex <- function(platform, url = NULL) {
  stopifnot(
    "`platform` must be a character scalar." = is.character(platform) &&
      length(platform) == 1L,
    "`url` must be NULL or a character scalar." = is.null(url) ||
      (is.character(url) && length(url) == 1L)
  )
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
#' @export
hash_url <- function(
  url,
  repo_url = NULL,
  commit = NULL,
  is_python = FALSE,
  ...
) {
  stopifnot(
    "`url` must be a character scalar." = is.character(url) &&
      length(url) == 1L,
    "`repo_url` must be NULL or a character scalar." = is.null(repo_url) ||
      (is.character(repo_url) && length(repo_url) == 1L),
    "`commit` must be NULL or a character scalar." = is.null(commit) ||
      (is.character(commit) && length(commit) == 1L),
    "`is_python` must be a logical scalar." = is.logical(is_python) &&
      length(is_python) == 1L
  )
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
#' @export
nix_sri_hash <- function(path) {
  stopifnot(
    "`path` must be a character scalar." = is.character(path) &&
      length(path) == 1L
  )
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
#' @export
try_get_nix_tarball_hash <- function(url) {
  stopifnot(
    "`url` must be a character scalar." = is.character(url) &&
      length(url) == 1L
  )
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
#' @export
hash_cran <- function(repo_url) {
  stopifnot(
    "`repo_url` must be a character scalar." = is.character(repo_url) &&
      length(repo_url) == 1L
  )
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
#' @export
hash_git_clone <- function(
  repo_url,
  commit,
  is_python = FALSE,
  ...
) {
  stopifnot(
    "`repo_url` must be a character scalar." = is.character(repo_url) &&
      length(repo_url) == 1L,
    "`commit` must be a character scalar." = is.character(commit) &&
      length(commit) == 1L,
    "`is_python` must be a logical scalar." = is.logical(is_python) &&
      length(is_python) == 1L
  )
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

  clone_url <- if (grepl("\\.git$", repo_url)) {
    repo_url
  } else {
    paste0(repo_url, ".git")
  }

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
#' @export
hash_git <- function(repo_url, commit, ...) {
  stopifnot(
    "`repo_url` must be a character scalar." = is.character(repo_url) &&
      length(repo_url) == 1L,
    "`commit` must be a character scalar." = is.character(commit) &&
      length(commit) == 1L
  )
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
#' for context.
#' @param url Character scalar with the download URL.
#' @param file Character scalar with the destination file path.
#' @param handle A curl handle; defaults to a fail-fast handle.
#' @param extra_diagnostics Optional character diagnostics appended to errors.
#' @return The curl response object, invisibly.
#' @export
try_download <- function(
  url,
  file,
  handle = curl::new_handle(failonerror = TRUE),
  extra_diagnostics = NULL
) {
  stopifnot(
    "`url` must be a character scalar." = is.character(url) &&
      length(url) == 1L,
    "`file` must be a character scalar." = is.character(file) &&
      length(file) == 1L,
    "`extra_diagnostics` must be NULL or character." = is.null(
      extra_diagnostics
    ) ||
      is.character(extra_diagnostics)
  )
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
#' @export
get_py_imports <- function(path) {
  stopifnot(
    "`path` must be a character scalar." = is.character(path) &&
      length(path) == 1L
  )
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
