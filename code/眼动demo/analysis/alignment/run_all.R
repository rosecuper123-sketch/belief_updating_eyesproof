project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

tag <- get_arg("--tag", "alignment")
mode <- get_arg("--mode", "final")
subjects <- get_arg("--subjects", NULL)
python <- get_arg("--python", "python")
rscript <- get_arg("--rscript", "Rscript")
resume <- get_arg("--resume", "TRUE")

project_dir <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment"
model_dir <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting"

if (tolower(resume) == "true" || resume == "1") {
  message("=== STEP 1: Build group behavior data ===")
  ok <- TRUE
  group_mat <- file.path(project_dir, "derived", paste0(tag, "_group_behavior_60.mat"))
  if (!file.exists(group_mat)) {
    subject_arg <- if (!is.null(subjects)) paste0("--subjects ", subjects) else ""
    cmd <- sprintf(
      '"%s" "%s/01_build_group_mat.R" --tag %s %s',
      rscript, project_dir, tag, subject_arg
    )
    message(cmd)
    ok <- system(cmd) == 0L
  } else {
    message("[skip] Group data exists: ", group_mat)
  }

  if (ok) {
    message("\n=== STEP 2: Fit M3.1 ===")
    fit_file <- file.path(project_dir, "fits", tag, paste0(tag, "_M3.1_fit.rds"))
    if (file.exists(fit_file)) {
      message("[skip] Fit exists: ", fit_file)
    } else {
      cmd <- sprintf(
        '"%s" "%s/02_fit_m31.R" --tag %s --mode %s --model-dir "%s"',
        rscript, project_dir, tag, mode, model_dir
      )
      message(cmd)
      ok <- system(cmd) == 0L
    }
  }

  if (ok) {
    message("\n=== STEP 3: Export trial latents ===")
    latent_file <- file.path(project_dir, "derived", paste0(tag, "_trial_latents.csv"))
    if (file.exists(latent_file)) {
      message("[skip] Latents exist: ", latent_file)
    } else {
      cmd <- sprintf(
        '"%s" "%s/03_export_latents.R" --tag %s',
        rscript, project_dir, tag
      )
      message(cmd)
      ok <- system(cmd) == 0L
    }
  }

  if (ok) {
    message("\n=== STEP 4: Extract eye windows for each subject ===")
    cmd <- sprintf(
      '"%s" "%s/04_extract_all_subjects.py" --python "%s"',
      python, project_dir, python
    )
    message(cmd)
    ok <- system(cmd) == 0L
  }

  if (ok) {
    message("\n=== STEP 5: Align latents with eye data ===")
    aligned_file <- file.path(project_dir, "aligned", "aligned_eye_latents.csv")
    if (file.exists(aligned_file)) {
      message("[skip] Aligned file exists: ", aligned_file)
    } else {
      cmd <- sprintf(
        '"%s" "%s/05_align_eye_latents.py" --latents "%s"',
        python, project_dir, latent_file
      )
      message(cmd)
      ok <- system(cmd) == 0L
    }
  }

  if (ok) {
    message("\n=== WORKFLOW COMPLETE ===")
    message("Aligned output: ", file.path(project_dir, "aligned", "aligned_eye_latents.csv"))
  }
}
