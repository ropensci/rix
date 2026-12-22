#' Internal Function That Formats the R Package Names Correctly for Nix.
#' @param r_pkgs Character, list of R packages to install.
#' @param ide Character scalar with the IDE name.
#' @return A list with elements `rPackages` and `archive_pkgs`.
#' @export
get_rpkgs <- function(r_pkgs, ide) {
  stopifnot(
    "`r_pkgs` must be NULL or character." = is.null(r_pkgs) ||
      is.character(r_pkgs),
    "`ide` must be a character scalar." = is.character(ide) &&
      length(ide) == 1L
  )
  # in case users pass something like c("dplyr", "tidyr@1.0.0")
  # r_pkgs will be "dplyr" only
  # and "tidyr@1.0.0" needs to be handled by fetchzips
  r_and_archive_pkgs <- detect_versions(r_pkgs)

  # overwrite r_pkgs
  r_pkgs <- r_and_archive_pkgs$cran_packages

  # get archive_pkgs
  archive_pkgs <- r_and_archive_pkgs$archive_packages

  r_pkgs <- if (ide %in% c("code", "codium")) {
    c(r_pkgs, "languageserver")
  } else {
    r_pkgs
  }

  r_pkgs <- sort(r_pkgs)

  # nolint start: object_name_linter
  rPackages <- paste(c("", r_pkgs), collapse = "\n      ")

  rPackages <- gsub("\\.", "_", rPackages)
  # nolint end

  list(
    "rPackages" = rPackages,
    "archive_pkgs" = archive_pkgs
  )
}

#' Internal function that generates the string containing the
#' correct Nix expression to get R packages.
#' @param rPackages Character, list of R packages to install.
#' @param flag_rpkgs Character, are there any R packages at all?
#' @export
# nolint start: object_name_linter
generate_rpkgs <- function(rPackages, flag_rpkgs) {
  stopifnot(
    "`rPackages` must be NULL or a character scalar." = is.null(rPackages) ||
      (is.character(rPackages) && length(rPackages) == 1L),
    "`flag_rpkgs` must be a character scalar." = is.character(flag_rpkgs) &&
      length(flag_rpkgs) == 1L
  )
  if (flag_rpkgs == "") {
    NULL
  } else {
    sprintf(
      "
  rpkgs = builtins.attrValues {
    inherit (pkgs.rPackages) %s;
  };
",
      rPackages
    )
  }
}
# nolint end

#' Internal function that generates the string containing
#' the correct Nix expression for installing local packages
#' @param local_r_pkgs Character, list of local R packages to install.
#' @param flag_local_r_pkgs Character, are there any local R packages at all?
#' @export
generate_local_r_pkgs <- function(local_r_pkgs, flag_local_r_pkgs) {
  stopifnot(
    "`local_r_pkgs` must be NULL or a character vector." = is.null(
      local_r_pkgs
    ) ||
      is.character(local_r_pkgs),
    "`flag_local_r_pkgs` must be a character scalar." = is.character(
      flag_local_r_pkgs
    ) &&
      length(flag_local_r_pkgs) == 1L
  )
  if (flag_local_r_pkgs == "") {
    NULL
  } else {
    sprintf(
      "
  local_r_pkgs = [
    %s
  ];
",
      fetchlocals(local_r_pkgs)
    )
  }
}

#' Internal function that generates the string containing the
#' correct Nix expression to get LaTeX packages.
#' @param tex_pkgs Character, list of LaTeX packages to install.
#' @export
generate_tex_pkgs <- function(tex_pkgs) {
  stopifnot(
    "`tex_pkgs` must be NULL or character." = is.null(tex_pkgs) ||
      is.character(tex_pkgs)
  )
  if (!is.null(tex_pkgs)) {
    tex_pkgs <- setdiff(sort(unique(tex_pkgs)), "scheme-small")

    tex_pkgs <- paste(c("", tex_pkgs), collapse = "\n      ")

    sprintf(
      "
  tex = (pkgs.texliveSmall.withPackages (ps: with ps; [%s
  ]));
",
      tex_pkgs
    )
  }
}

#' Internal function that generates the string containing the
#' correct Nix expression to get Python packages.
#' @param py_conf List. A list of two elements, `py_version` and `py_conf`.
#'   `py_version` must be of the form `"3.12"` for Python 3.12 and `py_conf`
#'   must be an atomic vector of packages names, for example
#'   `py_conf = c("polars", "plotnine", "great-tables")`.
#' @param flag_py_conf Character, are there any Python packages at all?
#' @export
generate_py_conf <- function(py_conf, flag_py_conf) {
  stopifnot(
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`flag_py_conf` must be a character scalar." = is.character(
      flag_py_conf
    ) &&
      length(flag_py_conf) == 1L
  )
  if (flag_py_conf == "") {
    NULL
  } else {
    py_version <- paste0(
      "python",
      gsub("\\.", "", py_conf$py_version),
      "Packages"
    )

    # I'm adding pip and ipykernel because Positron complains otherwise
    py_pkgs_str <- paste(
      c("", "pip", "ipykernel", sort(py_conf$py_pkgs)),
      collapse = "\n      "
    )

    # Python packages from git
    py_git_pkgs_str <- if (!is.null(py_conf$git_pkgs)) {
      fetch_py_gits(py_conf$git_pkgs, py_version)
    } else {
      ""
    }

    # Python packages from PyPI
    py_pypi_pkgs_str <- if (!is.null(py_conf$pypi_pkgs)) {
      fetch_pypis(py_conf$pypi_pkgs, py_version)
    } else {
      ""
    }

    extra_pkgs_defs <- paste(py_git_pkgs_str, py_pypi_pkgs_str, collapse = "\n")

    # Extract names of extra packages to add to the list
    # Matches "  name = ("
    extra_pkgs_names <- unlist(regmatches(
      extra_pkgs_defs,
      gregexpr(
        "(?<=\\s)[a-zA-Z0-9_]+(?=\\s*=\\s*\\()",
        extra_pkgs_defs,
        perl = TRUE
      )
    ))

    extra_pkgs_list <- if (length(extra_pkgs_names) > 0) {
      paste0(" ++ [ ", paste(extra_pkgs_names, collapse = " "), " ]")
    } else {
      ""
    }

    sprintf(
      "
%s
  pyconf = builtins.attrValues {
    inherit (pkgs.%s) %s;
  }%s;
",
      extra_pkgs_defs,
      py_version,
      py_pkgs_str,
      extra_pkgs_list
    )
  }
}

#' Internal function that generates the string containing the
#' correct Nix expression to get Jlthon packages.
#' @param jl_conf List. A list of two elements, `jl_version` and `jl_conf`.
#'   `jl_version` must be of the form `"1.10"` for Julia 1.10. Leave empty to
#'   use the latest version, or use `"lts"` for the long term support version.
#'   `jl_conf` must be an atomic vector of packages names, for example `jl_conf
#'   = c("TidierData", "TidierPlots")`.
#' @param flag_jl_conf Character, are there any Jlthon packages at all?
#' @export
generate_jl_conf <- function(jl_conf, flag_jl_conf) {
  stopifnot(
    "`jl_conf` must be NULL or a list." = is.null(jl_conf) || is.list(jl_conf),
    "`flag_jl_conf` must be a character scalar." = is.character(
      flag_jl_conf
    ) &&
      length(flag_jl_conf) == 1L
  )
  if (flag_jl_conf == "") {
    NULL
  } else {
    if (jl_conf$jl_version == "" || is.null(jl_conf$jl_version)) {
      jl_version <- "julia"
    } else if (jl_conf$jl_version == "lts") {
      jl_version <- "julia-lts"
    } else {
      jl_version <- paste0(
        "julia_",
        gsub("\\.", "", jl_conf$jl_version)
      )
    }
    jl_pkgs <- paste(
      c("", sprintf("\"%s\"", sort(jl_conf$jl_pkgs))),
      collapse = "\n      "
    )

    sprintf(
      "
  jlconf = pkgs.%s.withPackages [ %s
  ];
",
      jl_version,
      jl_pkgs
    )
  }
}

#' Internal function that formats the system package names
#' correctly for Nix.
#' @param system_pkgs Character, list of system packages to install.
#' @param r_pkgs Character, list of R packages to install.
#' @param py_conf List. A list of two elements, `py_version` and `py_conf`.
#'   `py_version` must be of the form `"3.12"` for Python 3.12 and `py_conf`
#'   must be an atomic vector of packages names, for example
#'   `py_conf = c("polars", "plotnine", "great-tables")`.
#' @param ide Character, ide to use.
#' @export
get_system_pkgs <- function(system_pkgs, r_pkgs, py_conf, ide) {
  stopifnot(
    "`system_pkgs` must be NULL or character." = is.null(system_pkgs) ||
      is.character(system_pkgs),
    "`r_pkgs` must be NULL or character." = is.null(r_pkgs) ||
      is.character(r_pkgs),
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`ide` must be a character scalar." = is.character(ide) &&
      length(ide) == 1L
  )
  # We always need these packages

  which_ide <- switch(
    ide,
    "code" = "vscode",
    "codium" = "vscodium",
    "positron" = "positron-bin",
    NULL
  )

  if (is.null(py_conf)) {
    py_version <- NULL
  } else {
    py_version <- paste0("python", gsub("\\.", "", py_conf$py_version))
  }

  system_pkgs <- sort(c(
    system_pkgs,
    which_ide,
    "R",
    "glibcLocales",
    "nix",
    py_version
  ))

  # If the user wants the R {quarto} package, then the quarto software needs to
  # be installed

  if (any(grepl("quarto", r_pkgs))) {
    system_pkgs <- unique(c(system_pkgs, "quarto", "which", "pandoc"))
  }
  if (any(grepl("rmarkdown", r_pkgs))) {
    system_pkgs <- unique(c(system_pkgs, "pandoc", "which"))
  }
  paste(c("", system_pkgs), collapse = "\n      ")
}


#' Internal function that generates the string containing
#' the correct Nix expression to get system packages.
#' @param system_pkgs Character, list of system packages to install.
#' @param r_pkgs Character, list of R packages packages to install.
#' @param py_conf List. A list of two elements, `py_version` and `py_conf`.
#'   `py_version` must be of the form `"3.12"` for Python 3.12 and `py_conf`
#'   must be an atomic vector of packages names, for example
#'   `py_conf = c("polars", "plotnine", "great-tables")`.
#' @param ide Character, ide to use.
#' @export
generate_system_pkgs <- function(system_pkgs, r_pkgs, py_conf, ide) {
  stopifnot(
    "`system_pkgs` must be NULL or character." = is.null(system_pkgs) ||
      is.character(system_pkgs),
    "`r_pkgs` must be NULL or character." = is.null(r_pkgs) ||
      is.character(r_pkgs),
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`ide` must be a character scalar." = is.character(ide) &&
      length(ide) == 1L
  )
  sprintf(
    "
  system_packages = builtins.attrValues {
    inherit (pkgs) %s;
  };
",
    get_system_pkgs(system_pkgs, r_pkgs, py_conf, ide)
  )
}


#' Internal function that generates the string
#' containing the correct Nix expression to get system packages.
#' @param git_pkgs Character, list of R packages to install from GitHub.
#' @param archive_pkgs Character, list of R packages to install from the CRAN
#' archives.
#' @param flag_git_archive Character, are there R packages from GitHub at all?
#' @param ... Further arguments passed down to methods.
#' @export
generate_git_archived_pkgs <- function(
  git_pkgs,
  archive_pkgs,
  flag_git_archive,
  ...
) {
  stopifnot(
    "`git_pkgs` must be NULL or a list." = is.null(git_pkgs) ||
      is.list(git_pkgs),
    "`archive_pkgs` must be NULL or character." = is.null(archive_pkgs) ||
      is.character(archive_pkgs),
    "`flag_git_archive` must be a character scalar." = is.character(
      flag_git_archive
    ) &&
      length(flag_git_archive) == 1L
  )
  if (flag_git_archive == "") {
    NULL
  } else {
    fetchpkgs(git_pkgs, archive_pkgs, ...)
  }
}

#' Internal function that generates the string
#' containing the correct Nix expression to set locales.
#' @export
generate_locale_variables <- function() {
  locale_defaults <- list(
    LANG = "en_US.UTF-8",
    LC_ALL = "en_US.UTF-8",
    LC_TIME = "en_US.UTF-8",
    LC_MONETARY = "en_US.UTF-8",
    LC_PAPER = "en_US.UTF-8",
    LC_MEASUREMENT = "en_US.UTF-8"
  )

  locale_variables <- getOption(
    "rix.nix_locale_variables",
    default = locale_defaults
  )

  valid_vars <- all(names(locale_variables) %in% names(locale_defaults))

  if (!isTRUE(valid_vars)) {
    stop(
      "`options(rix.nix_locale_variables = list())` ",
      "only allows the following element names (locale variables):\n",
      paste(names(locale_defaults), collapse = "; "),
      call. = FALSE
    )
  }

  locale_vars <-
    Map(
      function(x, nm) paste0(nm, " = ", '"', x, '"', ";"),
      nm = names(locale_variables),
      x = locale_variables
    )

  paste(locale_vars, collapse = "\n    ")
}


#' Internal function that generates the string containing
#' the correct Nix expression to get wrapped packages.
#' @param ide Character, defaults to "other". If you wish to use RStudio to work
#'   interactively use "rstudio" or "rserver" for the server version. Use "code"
#'   for Visual Studio Code. You can also use "radian", an interactive REPL. For
#'   other editors, use "other". This has been tested with RStudio, VS Code and
#'   Emacs. If other editors don't work, please open an issue.
#' @param attrib Character, set the correct wrapper for the Nix expression.
#' @param flag_git_archive Character, are there R packages from GitHub at all?
#' @param flag_rpkgs Character, are there any R packages at all?
#' @param flag_local_r_pkgs Character, are there any local R packages at all?
#' @param py_conf List or NULL, Python configuration with `py_version` and
#'   `py_pkgs`.
#' @param flag_py_conf Character, `"pyconf"` if Python packages are requested,
#'   `""` otherwise.
#' @export
generate_wrapped_pkgs <- function(
  ide,
  attrib,
  flag_git_archive,
  flag_rpkgs,
  flag_local_r_pkgs,
  py_conf = NULL,
  flag_py_conf = ""
) {
  stopifnot(
    "`ide` must be a character scalar." = is.character(ide) &&
      length(ide) == 1L,
    "`attrib` must be a named character vector." = is.character(attrib) &&
      !is.null(names(attrib)),
    "`flag_git_archive` must be a character scalar." = is.character(
      flag_git_archive
    ) &&
      length(flag_git_archive) == 1L,
    "`flag_rpkgs` must be a character scalar." = is.character(flag_rpkgs) &&
      length(flag_rpkgs) == 1L,
    "`flag_local_r_pkgs` must be a character scalar." = is.character(
      flag_local_r_pkgs
    ) &&
      length(flag_local_r_pkgs) == 1L,
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`flag_py_conf` must be a character scalar." = is.character(flag_py_conf) &&
      length(flag_py_conf) == 1L
  )
  if (
    !any(nzchar(c(flag_rpkgs, flag_git_archive, flag_local_r_pkgs))) &&
      ide != "arf"
  ) {
    return(NULL)
  } else if (ide %in% names(attrib)) {
    sprintf(
      "
  wrapped_pkgs = pkgs.%s.override {
    packages = pkgs.lib.flatten [ %s %s %s ];%s
  };
",
      attrib[ide],
      flag_git_archive,
      flag_rpkgs,
      flag_local_r_pkgs,
      generate_radian_py_override(ide, py_conf, flag_py_conf)
    )
  } else {
    NULL
  }
}

#' Helper to sync radian's Python version with `py_conf`
#'
#' Sets `radian`'s Python version to match the one requested in `py_conf` so
#' that `{reticulate}` inside `radian` uses the requested Python version rather
#' than `radian`'s default Python. Handles both newer nixpkgs (where `radian`
#' is a top-level package taking `python3Packages`) and older nixpkgs (where
#' `radian` lives under `python3XXPackages`).
#' @param ide Character, IDE selected by the user.
#' @param py_conf List or NULL, Python configuration with `py_version`.
#' @param flag_py_conf Character, `"pyconf"` if Python packages are requested.
#' @noRd
generate_radian_py_override <- function(
  ide,
  py_conf,
  flag_py_conf
) {
  if (ide != "radian" || flag_py_conf == "") {
    ""
  } else {
    py_pkgs_attr <- paste0(
      "python",
      gsub("\\.", "", py_conf$py_version),
      "Packages"
    )
    paste0(
      "\n    radian = if pkgs ? radian then pkgs.radian.override { ",
      "python3Packages = pkgs.",
      py_pkgs_attr,
      "; } else pkgs.",
      py_pkgs_attr,
      ".radian;"
    )
  }
}


#' Internal function that generates the string containing
#' the correct Nix expression to get wrapped packages.
#' @param flag_git_archive Character, are there R packages from GitHub at all?
#' @param flag_rpkgs Character, are there any R packages at all?
#' @param flag_tex_pkgs Character, are there any LaTex packages at all?
#' @param flag_py_conf Character, are there any Python packages at all?
#' @param flag_jl_conf Character, are there any Julia packages at all?
#' @param flag_local_r_pkgs Character, are there any wrapped packages at all?
#' @param flag_wrapper Character, are there any wrapped packages at all?
#' @param shell_hook Character, the mkShell's shellHook.
#' @param system_pkgs Character, list of system packages (to check for uv).
#' @param py_conf List with `py_version` and `py_pkgs`, or `NULL`.
#' @export
generate_shell <- function(
  flag_git_archive,
  flag_rpkgs,
  flag_tex_pkgs,
  py_conf,
  flag_py_conf,
  flag_jl_conf,
  flag_local_r_pkgs,
  flag_wrapper,
  shell_hook,
  system_pkgs = NULL
) {
  stopifnot(
    "`flag_git_archive` must be a character scalar." = is.character(
      flag_git_archive
    ) &&
      length(flag_git_archive) == 1L,
    "`flag_rpkgs` must be a character scalar." = is.character(flag_rpkgs) &&
      length(flag_rpkgs) == 1L,
    "`flag_tex_pkgs` must be a character scalar." = is.character(
      flag_tex_pkgs
    ) &&
      length(flag_tex_pkgs) == 1L,
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`flag_py_conf` must be a character scalar." = is.character(flag_py_conf) &&
      length(flag_py_conf) == 1L,
    "`flag_jl_conf` must be a character scalar." = is.character(flag_jl_conf) &&
      length(flag_jl_conf) == 1L,
    "`flag_local_r_pkgs` must be a character scalar." = is.character(
      flag_local_r_pkgs
    ) &&
      length(flag_local_r_pkgs) == 1L,
    "`flag_wrapper` must be a character scalar." = is.character(flag_wrapper) &&
      length(flag_wrapper) == 1L,
    "`shell_hook` must be a character scalar." = is.character(shell_hook) &&
      length(shell_hook) == 1L,
    "`system_pkgs` must be NULL or character." = is.null(system_pkgs) ||
      is.character(system_pkgs)
  )
  # Generate Python-specific shell hooks (LD_LIBRARY_PATH for uv, PYTHONPATH for py_src_dir)
  py_shell_hook <- generate_py_shell_hook(py_conf, system_pkgs)

  # Combine shell hooks
  all_hooks <- c(py_shell_hook, shell_hook)
  all_hooks <- all_hooks[nzchar(all_hooks)]
  combined_hook <- if (length(all_hooks) > 0) {
    paste0(
      "shellHook = ''\n    ",
      paste(all_hooks, collapse = "\n    "),
      "\n  '';"
    )
  } else {
    ""
  }

  gsub(
    "(?<=\\S) {2,}",
    " ",
    sprintf(
      "
  shell = pkgs.mkShell {
    %s
    %s
    %s
    buildInputs = pkgs.lib.flatten [ %s %s %s %s %s system_packages %s %s ];
    %s
  };",
      generate_locale_archive(detect_os()),
      generate_locale_variables(),
      generate_set_reticulate(py_conf, flag_py_conf),
      flag_git_archive,
      flag_rpkgs,
      flag_tex_pkgs,
      flag_py_conf,
      flag_jl_conf,
      flag_local_r_pkgs,
      flag_wrapper,
      combined_hook
    ),
    perl = TRUE
  )
}

#' Inherit pkgs shell for compatibility with rixpress
#' @export
generate_inherit <- function() {
  sprintf(
    "
in
  {
    inherit pkgs shell;
  }"
  )
}

#' Internal function to post-processes `default.nix`
#' files. Remove 2+ consecutive empty lines, only leaving one.
#' @param default.nix Character, default.nix lines.
#' @importFrom utils head
#' @export
remove_empty_lines <- function(default.nix) {
  stopifnot(
    "`default.nix` must be a character vector." = is.character(default.nix)
  )
  keep <- !(default.nix == "" & c(FALSE, head(default.nix, -1) == ""))

  default.nix[keep]
}

#' generate_set_reticulate Helper to set path to reticulate
#' @param py_conf List with `py_version` and `py_pkgs`, or `NULL`.
#' @param flag_py_conf Character, are there any Python packages at all?
#' @return A character string, empty when no Python packages are requested.
#' @export
generate_set_reticulate <- function(py_conf, flag_py_conf) {
  stopifnot(
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`flag_py_conf` must be a character scalar." = is.character(
      flag_py_conf
    ) &&
      length(flag_py_conf) == 1L
  )
  if (flag_py_conf == "") {
    ""
  } else {
    py_version <- paste0(
      "python",
      gsub("\\.", "", py_conf$py_version)
    )
    paste0('RETICULATE_PYTHON = "${pkgs.', py_version, '}/bin/python";\n')
  }
}

#' generate_py_shell_hook Helper to generate Python-specific shell hooks
#' @param py_conf Python configuration list
#' @param system_pkgs System packages list (to check for uv)
#' @export
generate_py_shell_hook <- function(py_conf, system_pkgs) {
  stopifnot(
    "`py_conf` must be NULL or a list." = is.null(py_conf) || is.list(py_conf),
    "`system_pkgs` must be NULL or character." = is.null(system_pkgs) ||
      is.character(system_pkgs)
  )
  hooks <- c()

  # Add LD_LIBRARY_PATH if uv is in system_pkgs
  # Required for Python packages that dynamically load libraries (e.g., numpy)
  if ("uv" %in% system_pkgs) {
    ld_library_hook <- paste0(
      "export LD_LIBRARY_PATH=",
      '"${pkgs.lib.makeLibraryPath (with pkgs; [ zlib gcc.cc glibc stdenv.cc.cc ])}":$LD_LIBRARY_PATH;'
    )
    hooks <- c(hooks, ld_library_hook)
  }

  # Add PYTHONPATH if py_src_dir is specified (for local package development)
  if (
    !is.null(py_conf) &&
      !is.null(py_conf$py_src_dir) &&
      nzchar(py_conf$py_src_dir)
  ) {
    pythonpath_hook <- paste0(
      'export PYTHONPATH=$PWD/',
      py_conf$py_src_dir,
      ':$PYTHONPATH;'
    )
    hooks <- c(hooks, pythonpath_hook)
  }

  if (length(hooks) > 0) {
    paste(hooks, collapse = "\n    ")
  } else {
    ""
  }
}


#' generate_locale_archive Adds a line to the shellHook to avoid locale warnings
#' @param os Character scalar with the operating system name.
#' @return A character.
#'
#' @examples
#' generate_locale_archive("Linux")
#' @export
generate_locale_archive <- function(os) {
  stopifnot(
    "`os` must be a character scalar." = is.character(os) && length(os) == 1L
  )
  if (os == "Linux" || os == "Darwin") {
    paste0(
      "LOCALE_ARCHIVE = if pkgs.stdenv.hostPlatform.isx86_64 && ",
      "pkgs.stdenv.hostPlatform.isLinux then ",
      "\"${pkgs.glibcLocales}/lib/locale/locale-archive\" else \"\";"
    )
  } else {
    stop("Operating System unsupported")
  }
}
