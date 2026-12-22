# nixr (staging copy)

This directory is the staging source for the separate `rstats-on-nix/nixr` repository, extracted from `rix` so rix, rixpress, and rixflake can share the low-level Nix building blocks.

It is not part of the rix package build; `^nixr$` is listed in the rix `.Rbuildignore`.
The `rix` working tree depends on `nixr` through `Imports: nixr` and `import(nixr)`.

To turn this directory into the initial commit of `nixr`, copy its contents to a checkout of `https://github.com/rstats-on-nix/nixr.git` and commit there. Do not commit this directory inside rix.

Modules:

- `R/nix_cli.R`: Nix CLI probes, process polling, environment purity toggles, shell availability helpers.
- `R/nix_fragments.R`: pure Nix expression fragments for R, system, LaTeX, Python, Julia, locale, shell, and reticulate.
- `R/nix_resolve.R`: available R/date data, nixpkgs URL resolution, OS/version detection, and generic renv.lock package resolution.
- `R/nix_fetch_hash.R`: git/CRAN archive fetchers, dependency extraction, remote commit resolution, and Nix hash helpers.
- `R/nix_config.R`: Cachix/nix.conf configuration, including the bundled `inst/extdata/nix.conf` template.
- `R/rprofile.R`: `.Rprofile` generation and runtime purity helpers.
- `R/nix_utils.R`: shared deparse helper.

Install and test from a checkout of this directory with:

```sh
R CMD INSTALL --library=/path/to/scratch-lib .
Rscript -e '.libPaths(c("/path/to/scratch-lib", .libPaths())); testthat::test_local(".")'
```
