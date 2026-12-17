#' Initiate and Maintain an Isolated, Project-Specific, and Runtime-Pure R
#' Setup via Nix.
#'
#' Creates an isolated project folder for a Nix-R configuration.
#' `rix::rix_init()` also adds, appends, or updates with or without backup a
#' custom `.Rprofile` file with code that initializes a startup R environment
#' without system's user libraries within a Nix software environment. Instead,
#' it restricts search paths to load R packages exclusively from the Nix store.
#' Additionally, it makes Nix utilities like `nix-shell` available to run system
#' commands from the system's RStudio R session, for both Linux and macOS.
#'
#' **Enhancement of computational reproducibility for Nix-R environments:**
#'
#' The primary goal of `rix::rix_init()` is to enhance the computational
#' reproducibility of Nix-R environments during runtime. Concretely, if you
#' already have a system or user library of R packages (if you have R installed
#' through the usual means for your operating system), using `rix::rix_init()`
#' will prevent Nix-R environments to load packages from the user library which
#' would cause issues. Notably, no restart is required as environmental
#' variables are set in the current session, in addition to writing an
#' `.Rprofile` file. This is particularly useful to make [rix::with_nix()]
#' evaluate custom R functions from any "Nix-to-Nix" or "System-to-Nix" R
#' setups. It introduces two side-effects that take effect both in a current or
#' later R session setup:
#'
#' 1. **Adjusting `R_LIBS_USER` path:**
#'    By default, the first path of `R_LIBS_USER` points to the user library
#'    outside the Nix store (see also [base::.libPaths()]). This creates
#'    friction and potential impurity as R packages from the system's R user
#'    library are loaded. While this feature can be useful for interactively
#'    testing an R package in a Nix environment before adding it to a `.nix`
#'    configuration, it can have undesired effects if not managed carefully.
#'    A major drawback is that all R packages in the `R_LIBS_USER` location need
#'    to be cleaned to avoid loading packages outside the Nix configuration.
#'    Issues, especially on macOS, may arise due to segmentation faults or
#'    incompatible linked system libraries. These problems can also occur
#'    if one of the (reverse) dependencies of an R package is loaded  along the
#'    process.
#'
#' 2. **Make Nix commands available when running system commands from RStudio:**
#'    In a host RStudio session not launched via Nix (`nix-shell`), the
#'    environmental variables from `~/.zshrc` or `~/.bashrc` may not be
#'    inherited. Consequently, Nix command line interfaces like `nix-shell`
#'    might not be found. The `.Rprofile` code written by `rix::rix_init()`
#'    ensures that Nix command line programs are accessible by adding the path
#'    of the "bin" directory of the default Nix profile,
#'    `"/nix/var/nix/profiles/default/bin"`, to the `PATH` variable in an
#'    RStudio R session.
#'
#' These side effects are particularly recommended when working in flexible R
#' environments, especially for users who want to maintain both the system's
#' native R setup and utilize Nix expressions for reproducible development
#' environments. This init configuration is considered pivotal to enhance the
#' adoption of Nix in the R community, particularly until RStudio in Nixpkgs is
#' packaged for macOS. We recommend calling `rix::rix_init()` prior to comparing R
#' code ran between two software environments with `rix::with_nix()`.
#'
#' `rix::rix_init()` is called automatically by `rix::rix()` when generating a
#' `default.nix` file, and when called by `rix::rix()` will only add the `.Rprofile`
#' if none exists. In case you have a custom `.Rprofile` that you wish to keep
#' using, but also want to benefit from what `rix_init()` offers, manually call
#' it and set the `rprofile_action` to `"append"`.
#'
#' @param project_path Character with the folder path to the isolated nix-R
#'   project. If the folder does not exist yet, it will be created.
#' @param rprofile_action Character. Action to take with `.Rprofile` file
#'   destined for `project_path` folder. Possible values include
#'   `"create_missing"`, which only writes `.Rprofile` if it does not yet exist
#'   (otherwise does nothing) - this is the action set when using `rix()` - ;
#'   `"create_backup"`, which copies the existing `.Rprofile` to a new backup
#'   file, generating names with POSIXct-derived strings that include the time
#'   zone information. A new `.Rprofile` file will be written with default code
#'   from `rix::rix_init()`; `"overwrite"` overwrites the `.Rprofile` file if it
#'   does exist; `"append"` appends the existing file with code that is tailored
#'   to an isolated Nix-R project setup.
#' @param message_type Character. Message type, defaults to `"simple"`, which
#'   gives minimal but sufficient feedback. Other values are currently `"quiet`,
#'   which writes `.Rprofile` without message, and `"verbose"`, which displays
#'   the mechanisms implemented to achieve fully controlled R project
#'   environments in Nix.
#' @family core functions
#' @export
#' @seealso [with_nix()]
#' @return Nothing, this function only has the side-effect of writing a file
#' called ".Rprofile" to the specified path.
#' @examples
#' \dontrun{
#' # create an isolated, runtime-pure R setup via Nix
#' project_path <- "./sub_shell"
#' if (!dir.exists(project_path)) dir.create(project_path)
#' rix_init(
#'   project_path = project_path,
#'   rprofile_action = "create_missing",
#'   message_type = c("simple")
#' )
#' }
rix_init <- function(
  project_path,
  rprofile_action = c(
    "create_missing",
    "create_backup",
    "overwrite",
    "append"
  ),
  message_type = c("simple", "quiet", "verbose")
) {
  message_type <- match.arg(
    message_type,
    choices = c("simple", "quiet", "verbose")
  )
  is_quiet <- message_type == "quiet"

  rprofile_action <- match.arg(
    rprofile_action,
    choices = c("create_missing", "create_backup", "overwrite", "append")
  )
  stopifnot(
    "`project_path` needs to be character of length 1" = is.character(
      project_path
    ) &&
      length(project_path) == 1L
  )

  if (isFALSE(is_quiet) && identical(Sys.getenv("TESTTHAT"), "false")) {
    cat(
      "\n### Bootstrapping isolated, project-specific, and runtime-pure",
      "R setup via Nix ###\n\n"
    )
  }
  if (isFALSE(dir.exists(project_path))) {
    dir.create(path = project_path, recursive = TRUE)
    project_path <- normalizePath(path = project_path)
    if (isFALSE(is_quiet) && identical(Sys.getenv("TESTTHAT"), "false")) {
      cat("==> Created isolated nix-R project folder:\n", project_path, "\n")
    }
  } else {
    project_path <- normalizePath(path = project_path)
    if (isFALSE(is_quiet) && identical(Sys.getenv("TESTTHAT"), "false")) {
      cat(
        "==> Existing isolated nix-R project folder:\n",
        project_path,
        "\n"
      )
    }
  }

  # create project-local `.Rprofile` with pure settings
  # first create the call, deparse it, and write it to .Rprofile
  rprofile_quoted <- nix_rprofile()
  rprofile_deparsed <- deparse_chr1(expr = rprofile_quoted, collapse = "\n")
  rprofile_file <- file.path(project_path, ".Rprofile")

  rprofile_text <- get_rprofile_text(rprofile_deparsed)

  # This function creates the connection, write the text
  # and closes the connection
  # Makes it "as pure as possible"
  write_rprofile <- function(rprofile_text, rprofile_file, mode) {
    create_rprofile_con <- function(rprofile_file, mode) {
      rprofile_con <- file(
        rprofile_file,
        open = mode,
        encoding = "native.enc"
      )
    }

    rprofile_con <- create_rprofile_con(rprofile_file, mode)
    writeLines(enc2utf8(rprofile_text), rprofile_con, useBytes = TRUE)
    on.exit(close(rprofile_con))
  }

  is_nix_r <- is_nix_r_session()
  is_rstudio <- is_rstudio_session()

  # signal message if not quiet
  message_r_session_nix_rstudio(is_nix_r, is_rstudio, message_type)

  # Test for existence and size instead of only existence,
  # as an active file connection makes the file exist, but is empty
  # Consider empty files as not existing to avoid not writing
  # .Rprofile
  rprofile_exists <- file.exists(rprofile_file) &&
    `!=`(file.size(rprofile_file), 0L)

  timestamp <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")
  rprofile_backup <- paste0(rprofile_file, "_backup_", timestamp)

  switch(
    rprofile_action,
    create_missing = {
      if (isTRUE(rprofile_exists)) {
        if (isFALSE(is_quiet)) {
          cat(
            "\n* Keep existing `.Rprofile`. in `project_path`:\n",
            paste0(project_path, "/"),
            "\n"
          )
        }
      } else {
        write_rprofile(
          rprofile_text,
          rprofile_file = rprofile_file,
          mode = "wb"
        )
        if (isFALSE(is_quiet)) {
          message_rprofile(action_string = "Added", project_path = project_path)
        }
      }
      set_message_session_PATH(message_type = message_type)
    },
    create_backup = {
      if (isTRUE(rprofile_exists)) {
        file.copy(from = rprofile_file, to = rprofile_backup)
        write_rprofile(
          rprofile_text,
          rprofile_file = rprofile_file,
          mode = "wb"
        )
        if (isFALSE(is_quiet) && identical(Sys.getenv("TESTTHAT"), "false")) {
          cat(
            "\n==> Backed up existing `.Rprofile` in file:\n",
            rprofile_backup,
            "\n"
          )
          message_rprofile(
            action_string = "Overwrote",
            project_path = project_path
          )
        }

        if (
          message_type == "verbose" &&
            identical(Sys.getenv("TESTTHAT"), "false")
        ) {
          cat("\n* Current lines of local `.Rprofile` are\n:")
          cat(readLines(con = rprofile_file), sep = "\n")
        }
        set_message_session_PATH(message_type = message_type)
      } else {
        cat("\n* No existing `.Rprofile` to backup, creating one instead...\n:")
        rix_init(
          project_path = project_path,
          rprofile_action = "create_missing",
          message_type = message_type
        )
      }
    },
    overwrite = {
      write_rprofile(rprofile_text, rprofile_file = rprofile_file, mode = "wb")
      if (isTRUE(rprofile_exists)) {
        message_rprofile(
          action_string = "Overwrote",
          project_path = project_path
        )
      } else {
        message_rprofile(
          action_string = "Added",
          project_path = project_path
        )
      }
    },
    append = {
      write_rprofile(rprofile_text, rprofile_file = rprofile_file, mode = "a+")
      message_rprofile(
        action_string = "Appended",
        project_path = project_path
      )
    }
  )

  if (message_type == "verbose" && identical(Sys.getenv("TESTTHAT"), "false")) {
    cat("\n\n* Current lines of local `.Rprofile` are:\n\n")
    cat(readLines(con = rprofile_file), sep = "\n")
  }
}
