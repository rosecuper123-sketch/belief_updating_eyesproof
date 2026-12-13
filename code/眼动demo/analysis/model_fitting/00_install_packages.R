args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

project_dir <- get_arg("--project-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting")
lib_dir <- get_arg("--lib-dir", file.path(project_dir, "Rlib"))
dir.create(lib_dir, recursive = TRUE, showWarnings = FALSE)
.libPaths(c(lib_dir, .libPaths()))

required <- c("posterior", "loo", "R.matlab", "data.table")

cran <- "https://cloud.r-project.org"
installed_in_project_lib <- function(package) dir.exists(file.path(lib_dir, package))
missing_cran <- required[!vapply(required, installed_in_project_lib, logical(1))]
if (length(missing_cran)) {
  install.packages(missing_cran, lib = lib_dir, repos = cran, dependencies = TRUE)
}

if (!installed_in_project_lib("cmdstanr")) {
  install.packages(
    "cmdstanr",
    lib = lib_dir,
    repos = c("https://stan-dev.r-universe.dev", cran),
    dependencies = TRUE
  )
}

all_required <- c("cmdstanr", required)
missing_local <- all_required[!vapply(all_required, installed_in_project_lib, logical(1))]
if (length(missing_local)) {
  stop(
    "These packages were not installed in the project R library: ",
    paste(missing_local, collapse = ", "),
    ". Check the download messages above, then rerun this script."
  )
}

cmdstan_path <- "C:/Users/HONOR/.cmdstan/cmdstan-2.38.0"
if (!dir.exists(cmdstan_path)) {
  stop("CmdStan directory not found: ", cmdstan_path)
}

cmdstanr::set_cmdstan_path(cmdstan_path)
cat("R version: ", R.version.string, "\n", sep = "")
cat("R library paths:\n")
print(.libPaths())
cat("cmdstanr version: ", as.character(utils::packageVersion("cmdstanr")), "\n", sep = "")
cat("CmdStan path: ", cmdstanr::cmdstan_path(), "\n", sep = "")

toolchain_ok <- cmdstanr::check_cmdstan_toolchain(fix = FALSE, quiet = FALSE)
if (isFALSE(toolchain_ok)) stop("CmdStan toolchain check failed.")

status <- data.frame(
  package = all_required,
  version = vapply(all_required, function(x) {
    as.character(utils::packageVersion(x, lib.loc = lib_dir))
  }, character(1))
)
print(status, row.names = FALSE)
cat("Environment check completed successfully.\n")
