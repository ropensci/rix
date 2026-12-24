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
  nixr::available_df()
}

#' List Available R Versions from the rstats-on-nix Fork of Nixpkgs
#' @return A character vector containing the available R versions.
#' @family available versions
#' @export
#'
#' @examples
#' available_r()
available_r <- function() {
  nixr::available_r()
}

#' List Available Dates for R and Bioconductor Releases
#' @return A character vector containing the available dates
#' @family available versions
#' @export
#'
#' @examples
#' available_dates()
available_dates <- function() {
  nixr::available_dates()
}
