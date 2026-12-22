#' Avoid impure R library paths in the Nix runtime caused by default
#' `.libPaths()` mechanism in Nix.
#'
#' Remove the global library tree of the default user library location
#' (`R_LIBS_USER`) in Nix, which is the same as the used by the host operating
#' system. This entry is at the first positio of `.libPaths()`. It addresses an
#' issue that arises when combining R environments managed by the host operating
#  system with those managed by Nix on the same computer. Due to the current
#' packaging approach of R in Nix, it is challenging to maintain runtime-pure R
#' library paths. `nix-shell --pure` also does not resolve the issue. By
#' default, R packages are loaded from user-specific library directories of the
#' host operating system, which can lead wrong behavior on Unix systems and
#' segmentation faults on MacOS (Darwin).  In this context, "runtime-pure"
#' refers to ensuring  that R only uses packages from `.libPaths()` in the Nix
#' store, avoiding any unintended loading of R packages installed outside Nix.
#'  @return Invisibly returns previous (if no `R_LIBS_USER` not in
#' `.libPaths()`) or updated `.libPaths()` library paths as character vector.
#' @export
remove_r_libs_user <- function() {
  current_paths <- .libPaths()
  userlib_paths <- Sys.getenv("R_LIBS_USER")
  stopifnot(
    "`.libPaths()` must be a character vector." = is.character(current_paths),
    "`R_LIBS_USER` must be a character scalar." = is.character(userlib_paths) &&
      length(userlib_paths) == 1L
  )
  if (!nzchar(userlib_paths)) {
    return(invisible(current_paths))
  }
  userlib_paths <- strsplit(
    userlib_paths,
    split = .Platform$path.sep,
    fixed = TRUE
  )[[1]]
  userlib_paths <- userlib_paths[nzchar(userlib_paths)]
  if (length(userlib_paths) == 0L) {
    return(invisible(current_paths))
  }
  userlib_paths <- path.expand(userlib_paths)
  userlib_paths <- normalizePath(
    userlib_paths,
    winslash = "/",
    mustWork = FALSE
  )
  # Literal path equality avoids regex matching on metacharacters or an empty
  # R_LIBS_USER removing every library path.
  is_userlib <- current_paths %in% userlib_paths
  updated_paths <- if (any(is_userlib)) {
    .libPaths(current_paths[!is_userlib])
  } else {
    current_paths
  }
  # sets new library path without user library, making nix-R pure at
  # run-time
  invisible(updated_paths)
}

#' Set `LD_LIBRARY_PATH` to `""`.

#' We currently use this helper when not in a Nix R session in both `nix_build()`
#' and `with_nix()`.
#' On some systems, like Ubuntu 22.04, we found that a preset
#' `LD_LIBRARY_PATH` environment variable in the system's R session
#' (R installed via apt) is responsible for causing  a segmentation fault
#' for both `nix-build` and `nix-shell` when invoked via
#' `sys::exec_internal()`, `base::system()` or `base::system2()` from R.
#' This seems due to incompatible linked libraries or permission issue that
#' conflict when mixing Nix packages and libraries from the system.
#' Therefore, we set it to `""` and set  back the default (old)
#' `LD_LIBRARY_PATH` when `with_nix()` exits. For newer RStudio versions,
#'  LD_LIBRARY_PATH is not `""` anymore
#' https://github.com/rstudio/rstudio/issues/12585 => seems to work since
#' RStudio 2023.12.0-daily+346 ; however, since we want to go back in time, too,
#' we'll leave that tweak to ensure properly working behavior.
#' @return returns old value for `LD_LIBRARY_PATH` environment variable
#' @export
fix_ld_library_path <- function() {
  old_ld_library_path <- Sys.getenv("LD_LIBRARY_PATH")
  Sys.setenv(LD_LIBRARY_PATH = "")
  invisible(old_ld_library_path)
}

#' Poll a finished blocking process and print status when requested.
#' @param cmd Character scalar with the command name.
#' @param proc Process result from `sys::exec_internal()`.
#' @param what Character scalar: one of "nix-build", "expr", "nix-hash".
#' @param message_type Character scalar: one of "simple", "quiet", "verbose".
#' @return Invisibly returns `NULL`.
#' @export
poll_sys_proc_blocking <- function(
  cmd,
  proc,
  what = c("nix-build", "expr", "nix-hash"),
  message_type = c("simple", "quiet", "verbose")
) {
  stopifnot(
    "`cmd` must be a character scalar." = is.character(cmd) &&
      length(cmd) == 1L,
    "`proc` must be a list." = is.list(proc),
    "`proc$status` must be a numeric scalar." = is.numeric(proc$status) &&
      length(proc$status) == 1L
  )
  what <- match.arg(what, choices = c("nix-build", "expr", "nix-hash"))
  message_type <- match.arg(
    message_type,
    choices = c("simple", "quiet", "verbose")
  )
  is_quiet <- message_type == "quiet"

  status <- proc$status
  if (isFALSE(is_quiet) && identical(Sys.getenv("TESTTHAT"), "false")) {
    if (status == 0L) {
      cat(paste0("\n==> ", sys::as_text(proc$stdout)))
      cat(paste0("\n==> `", what, "` succeeded!", "\n"))
    } else {
      msg <- nix_build_exit_msg(status)
      cat(paste0("`", cmd, "`", " failed with ", msg))
    }
  }

  # return(invisible(status))
}

#' Poll running non-blocking process started previously via.
#' `sys::exec_background()`
#'
#' Typically, it is used for a `nix-build` process launched via `nix_build()`
#' wrapper. The process status is queried via
#' `sys::exec_status(cmd, wait = TRUE)`, there it behaves not strictly like
#' how one would expect from non-blocking code execution, because the R console
#' will not get free until the process is finished (status 0) or exits early
#' with an error code. The waiting is implemented to not create race conditions
#'
#' @param cmd Character scalar with the command name.
#' @param proc Process ID returned by `sys::exec_background()`.
#' @param what Character scalar: one of "nix-build", "expr", "nix-hash".
#' @param message_type Character scalar: one of "simple", "quiet", "verbose".
#' @return Invisibly returns the process status.
#' @export
poll_sys_proc_nonblocking <- function(
  cmd,
  proc,
  what = c("nix-build", "expr", "nix-hash"),
  message_type = c("simple", "quiet", "verbose")
) {
  stopifnot(
    "`cmd` must be a character scalar." = is.character(cmd) &&
      length(cmd) == 1L,
    "`proc` must be a numeric scalar process ID." = is.numeric(proc) &&
      length(proc) == 1L
  )
  what <- match.arg(what, choices = c("nix-build", "expr", "nix-hash"))
  message_type <- match.arg(
    message_type,
    choices = c("simple", "quiet", "verbose")
  )
  is_quiet <- message_type == "quiet"

  if (message_type == "verbose") {
    cat(paste0("* Process ID (PID) is ", proc))
    cat("\n==> receiving stdout and stderr streams from `nix-build`...\n")
  }

  status <- sys::exec_status(proc, wait = TRUE)

  if (is.na(status)) {
    tools::pskill(pid = proc)
    stop(
      "`nix_build()` likely interrupted by SIGINT (ctrl+c)\n",
      "Stop process with PID ",
      proc
    )
  }

  if (isFALSE(is_quiet)) {
    if (status == 0L) {
      cat(paste0("\n==> `", what, "` succeeded!"))
    }
  }

  return(invisible(status))
}

#' Check whether a numeric value is close to an integer.
#' @param x Numeric vector to check.
#' @param tol Numeric tolerance, defaults to `.Machine$double.eps^0.5`.
#' @return Logical vector of the same length as `x`.
#' @export
is_integerish <- function(x, tol = .Machine$double.eps^0.5) {
  stopifnot(
    "`x` must be numeric." = is.numeric(x),
    "`tol` must be a positive numeric scalar." = is.numeric(tol) &&
      length(tol) == 1L &&
      tol > 0
  )
  return(abs(x - round(x)) < tol)
}

#' Check whether the `nix-build` executable is on `PATH`.
#' @return Invisibly returns a logical scalar.
#' @export
nix_build_installed <- function() {
  which_nix_build <- Sys.which("nix-build")
  if (nzchar(which_nix_build)) {
    return(invisible(TRUE))
  } else {
    return(invisible(FALSE))
  }
}

#' Map a `nix-build` exit code to a human-readable message.
#' @param x Exit code as numeric or character.
#' @return A character scalar with the explanation.
#' @export
nix_build_exit_msg <- function(x) {
  stopifnot(
    "`x` must be a scalar exit code." = length(x) == 1L
  )
  x_char <- as.character(x)

  err_msg <- switch(
    x_char,
    "100" = "generic build failure (100).",
    "101" = "build timeout (101).",
    "102" = "hash mismatch (102).",
    "104" = "not deterministic (104).",
    stop(paste0("general exit code ", x_char, "."))
  )

  return(err_msg)
}

#' Stop with descriptive error how to solve when `nix-shell` cannot be found
#' in current shell environment or R session.
#' @param msg Character scalar with the error message.
#' @return Does not return; always signals an error.
#' @export
stop_no_nix_shell <- function(msg = no_nix_shell_msg()) {
  stopifnot(
    "`msg` must be a character scalar." = is.character(msg) &&
      length(msg) == 1L
  )
  stop(
    msg,
    call. = FALSE
  )
}

#' Return the message shown when `nix-shell` is unavailable.
#' @return Character scalar with installation guidance.
#' @export
no_nix_shell_msg <- function() {
  paste0(
    "`nix-shell` is needed but is not available in your current ",
    "shell environment.\n",
    "* If you are in an R session of your host operating system, you
    either\n1a) need to install Nix first, or if you have already done so ",
    "\n",
    "To install, we suggest you follow https://zero-to-nix.com/start/install .",
    "\n",
    "1b) make sure that the location of the nix store is in the `PATH`
    variable of this R session (mostly necessary in RStudio).\n",
    "* If you ran `with_nix()` from R launched in a `nix-shell`, you need
    to make sure that `pkgs.nix` is in the `buildInput` for ",
    "`pkgs.mkShell`.\nIf you used `rix::rix()` to generate your main nix
    configuration of this session, just regenerate it with the additonal
    argument `system_pkgs = 'nix'."
  )
}


#' Return whether `nix-shell` is available on `PATH`.
#' @return Logical scalar.
#' @export
nix_shell_available <- function() {
  which_nix_shell <- Sys.which("nix-shell")
  is_available <- nzchar(which_nix_shell)
  return(is_available)
}
