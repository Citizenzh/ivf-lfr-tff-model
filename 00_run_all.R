# =============================================================================
# 00_run_all.R -- run the model-development pipeline in order
#
# This archive contains only the model-development chain: from the analysis
# dataset through to the final random forest. Post-hoc analyses (collinearity
# diagnostics, model comparison, internal validation, risk stratification,
# SHAP interpretation, figures and the Shiny calculator) are not part of this
# repository.
#
# Usage
#   Rscript 00_run_all.R                 # run every stage
#   Rscript 00_run_all.R 1 2 3           # run selected stages only
#
# Each stage writes its outputs to outputs/ and, where a later stage depends on
# it, to outputs/cache/. Stages can therefore be re-run individually without
# redoing everything.
#
# Stage | Script                                   | Produces
# ------+------------------------------------------+--------------------------
#   1   | R/01_data_preparation.R                  | analysis set, 80:20 split, Table 1
#   2   | R/02_multiple_imputation.R               | 30 imputed datasets (PMM and RF)
#   3   | R/04_permutation_importance.R            | variable ranking, nine algorithms
#   4   | R/05_variable_selection_nested_cv.R      | predictor count per algorithm
#   5   | R/06_hyperparameter_search.R             | Table S2.2, pooled CV-AUC
#   6   | R/07_final_model.R                       | Table 3, apparent and test performance
#
# Note on runtime. Stages 3, 4 and 5 (permutation importance, nested
# cross-validation and hyperparameter search) each perform tens of thousands of
# model fits and together account for almost all of the total runtime. For a
# first pass, stages 1, 2 and 6 can be run alone; each stage caches what it
# produces, so the expensive ones can be started later without repeating the
# cheap ones.
# =============================================================================

# -----------------------------------------------------------------------------
# Resolve project root from this script's own location
# -----------------------------------------------------------------------------
# The UTF-8 locale guard normally lives at the top of config.R, but the root has
# to be resolved -- and setwd() has to succeed -- before config.R can be sourced.
# On a Windows machine running a non-UTF-8 locale, setwd() to a directory whose
# name contains non-ASCII characters fails with "cannot change working
# directory", so the guard is repeated here.
if (!grepl("utf-?8", Sys.getlocale("LC_CTYPE"), ignore.case = TRUE)) {
  for (loc in c("Chinese (Simplified)_China.utf8", "Chinese_China.utf8",
                "English_United States.utf8", "en_US.UTF-8", "C.UTF-8")) {
    got <- suppressWarnings(tryCatch(Sys.setlocale("LC_CTYPE", loc),
                                     error = function(e) ""))
    if (nzchar(got)) break
  }
}

args_all <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args_all, value = TRUE)
if (length(file_arg) == 1) {
  ROOT <- dirname(normalizePath(sub("^--file=", "", file_arg), mustWork = FALSE))
} else {
  ROOT <- getwd()
}
Sys.setenv(IVF_ROOT = ROOT)
setwd(ROOT)

source(file.path(ROOT, "config.R"), local = FALSE)

# -----------------------------------------------------------------------------
# Which stages to run
# -----------------------------------------------------------------------------
requested <- suppressWarnings(as.integer(commandArgs(trailingOnly = TRUE)))
if (length(requested) == 0 || anyNA(requested)) requested <- 1:6

# Stage indices are sequential here, but the script filenames keep their
# original numbers (03 is absent because collinearity diagnostics are not part
# of this model-only archive).
stages <- list(
  `1` = "R/01_data_preparation.R",
  `2` = "R/02_multiple_imputation.R",
  `3` = "R/04_permutation_importance.R",
  `4` = "R/05_variable_selection_nested_cv.R",
  `5` = "R/06_hyperparameter_search.R",
  `6` = "R/07_final_model.R"
)

# -----------------------------------------------------------------------------
# Shared environment
# -----------------------------------------------------------------------------
# All stages share one environment so that objects created early (the imputed
# datasets, for instance) remain available downstream without being written to
# disk as large binaries.
PIPELINE_ENV <- new.env(parent = globalenv())

run_stage <- function(i) {
  script <- stages[[as.character(i)]]
  path <- file.path(ROOT, script)
  if (!file.exists(path)) {
    warning("Stage ", i, " skipped: file not found -> ", script)
    return(invisible(FALSE))
  }
  message("\n", strrep("=", 72))
  message("Stage ", i, ": ", script)
  message(strrep("=", 72))
  t0 <- Sys.time()
  ok <- tryCatch({
    sys.source(path, envir = PIPELINE_ENV, keep.source = FALSE)
    TRUE
  }, error = function(e) {
    message("Stage ", i, " failed: ", conditionMessage(e))
    FALSE
  })
  dt <- as.numeric(difftime(Sys.time(), t0, units = "mins"))
  message(sprintf("Stage %d %s in %.1f min", i,
                  if (ok) "completed" else "FAILED", dt))
  invisible(ok)
}

# -----------------------------------------------------------------------------
# Execute
# -----------------------------------------------------------------------------
results <- vapply(requested, run_stage, logical(1))

message("\n", strrep("=", 72))
message("Pipeline summary")
message(strrep("=", 72))
for (k in seq_along(requested)) {
  message(sprintf("  stage %2d  %-36s  %s", requested[k],
                  stages[[as.character(requested[k])]],
                  if (results[k]) "ok" else "FAILED"))
}
if (!all(results)) {
  warning("One or more stages failed; see the messages above.")
}
