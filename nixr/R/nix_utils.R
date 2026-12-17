#' Deparse expression into string (character vector of length 1)
#'
#' This re-implements what `deparse1()` does, because the function has only been
#' around since 4.0.0
#' @param expr any **R** expression
#' @param width_cutoff Integer scalar passed to `deparse()`.
#' @param collapse Character scalar used to join deparsed lines.
#' @param ... Further arguments passed to `deparse()`.
#' @return representation of `expr` as character vector of length 1
#' @author R Core Team
#' @export
deparse_chr1 <- function(expr, width_cutoff = 500L, collapse = " ", ...) {
  stopifnot(
    "`width_cutoff` must be a positive numeric scalar." = is.numeric(
      width_cutoff
    ) &&
      length(width_cutoff) == 1L &&
      width_cutoff > 0,
    "`collapse` must be a character scalar." = is.character(collapse) &&
      length(collapse) == 1L
  )
  paste(deparse(expr, width_cutoff, ...), collapse = collapse)
}
