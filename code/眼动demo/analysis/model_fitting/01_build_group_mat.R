project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages(library(R.matlab))

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

project_dir <- get_arg(
  "--project-dir",
  "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting"
)
data_dir <- get_arg("--data-dir", file.path(project_dir, "data_behav"))
manifest_file <- get_arg(
  "--manifest",
  "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/data_valid/data_valid_manifest.csv"
)
tag <- get_arg("--tag", "eye_valid7")
subject_arg <- get_arg("--subjects", NULL)
out_dir <- get_arg("--output-dir", file.path(project_dir, "derived"))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

canonical_subject <- function(x) {
  hit <- regmatches(x, regexpr("(?i)S(?:UB)?[0-9]+", x, perl = TRUE))
  if (!length(hit) || is.na(hit) || !nzchar(hit)) return(NA_character_)
  n <- as.integer(gsub("(?i)S|UB", "", hit, perl = TRUE))
  paste0("S", n)
}

find_named_recursive <- function(x, target) {
  if (!is.list(x)) return(NULL)
  nms <- names(x)
  if (!is.null(nms) && target %in% nms) return(x[[target]])
  for (element in x) {
    ans <- find_named_recursive(element, target)
    if (!is.null(ans)) return(ans)
  }
  NULL
}

extract_point3 <- function(mat) {
  if (!is.null(mat$estimation) && is.list(mat$estimation)) {
    fields <- dimnames(mat$estimation)[[1]]
    if (!is.null(fields) && "point3" %in% fields) {
      return(as.numeric(mat$estimation[[which(fields == "point3")[1]]])[1])
    }
    direct <- find_named_recursive(mat$estimation, "point3")
    if (!is.null(direct)) return(as.numeric(direct)[1])
  }
  candidates <- names(mat)[grepl("point3", names(mat), ignore.case = TRUE)]
  if (length(candidates)) return(as.numeric(mat[[candidates[1]]])[1])
  stop("Could not find estimation.point3")
}

if (!dir.exists(data_dir)) stop("Behavior directory not found: ", data_dir)
mat_files <- list.files(data_dir, pattern = "\\.mat$", full.names = TRUE)
if (!length(mat_files)) stop("No .mat files found in: ", data_dir)

file_subject <- vapply(basename(mat_files), canonical_subject, character(1))
if (anyNA(file_subject)) stop("Could not parse subject ID from: ", paste(basename(mat_files[is.na(file_subject)]), collapse = ", "))
if (anyDuplicated(file_subject)) stop("More than one MAT file found for: ", paste(unique(file_subject[duplicated(file_subject)]), collapse = ", "))
names(mat_files) <- file_subject

if (!is.null(subject_arg)) {
  subjects <- vapply(strsplit(subject_arg, ",", fixed = TRUE)[[1]], canonical_subject, character(1))
} else {
  if (!file.exists(manifest_file)) stop("Manifest not found and --subjects was not supplied: ", manifest_file)
  manifest <- utils::read.csv(manifest_file, stringsAsFactors = FALSE, check.names = FALSE, fileEncoding = "UTF-8-BOM")
  required_manifest <- c("subject", "decision")
  if (!all(required_manifest %in% names(manifest))) stop("Manifest must contain: subject, decision")
  keep <- manifest$decision %in% c("include_primary", "include_caution")
  subjects <- vapply(manifest$subject[keep], canonical_subject, character(1))
}
subjects <- unique(subjects)
if (!length(subjects) || anyNA(subjects)) stop("Subject list is empty or invalid.")
missing_files <- setdiff(subjects, names(mat_files))
if (length(missing_files)) stop("No behavior MAT file for: ", paste(missing_files, collapse = ", "))

n_subjects <- length(subjects)
n_trials <- 60L
result <- array(NA_integer_, dim = c(n_subjects, n_trials, 2L))
meanp <- matrix(NA_real_, nrow = 1L, ncol = n_subjects)
trial_rows <- vector("list", n_subjects)
qc_rows <- vector("list", n_subjects)

for (s in seq_along(subjects)) {
  subject <- subjects[[s]]
  path <- unname(mat_files[[subject]])
  mat <- R.matlab::readMat(path)
  h <- mat$haveres2
  if (is.null(h)) stop(subject, ": missing haveres2")
  h <- as.matrix(h)
  if (!identical(dim(h), c(n_trials, 4L))) {
    stop(subject, ": haveres2 must be 60 x 4; found ", paste(dim(h), collapse = " x "))
  }
  choice <- as.integer(h[, 1])
  reward <- as.integer(h[, 3])
  rt_sec <- as.numeric(h[, 2])
  score <- as.numeric(h[, 4])
  if (anyNA(choice) || any(!choice %in% 0:1)) stop(subject, ": choice is not binary 0/1")
  if (anyNA(reward) || any(!reward %in% 0:1)) stop(subject, ": reward is not binary 0/1")
  p0 <- extract_point3(mat) / 100
  if (!is.finite(p0) || p0 <= 0 || p0 >= 1) stop(subject, ": p0 must be strictly between 0 and 1; found ", p0)

  result[s, , 1] <- choice
  result[s, , 2] <- reward
  meanp[1, s] <- p0
  trial_rows[[s]] <- data.frame(
    subject = subject,
    subject_index = s,
    trial_in_block = seq_len(n_trials),
    choice = choice,
    reward = reward,
    rt_sec = rt_sec,
    score = score,
    p0 = p0,
    source_file = basename(path),
    stringsAsFactors = FALSE
  )
  qc_rows[[s]] <- data.frame(
    subject = subject,
    source_file = basename(path),
    n_trials = nrow(h),
    p0 = p0,
    choice_rate = mean(choice),
    reward_rate = mean(reward),
    mean_rt_sec = mean(rt_sec, na.rm = TRUE),
    stringsAsFactors = FALSE
  )
}

behavior_trials <- do.call(rbind, trial_rows)
subject_index <- data.frame(subject_index = seq_along(subjects), subject = subjects)
build_qc <- do.call(rbind, qc_rows)

mat_out <- file.path(out_dir, paste0(tag, "_group_behavior_60.mat"))
R.matlab::writeMat(
  mat_out,
  result = result,
  meanp = meanp,
  subject_numeric = matrix(as.integer(sub("S", "", subjects)), nrow = 1L),
  nTrials = n_trials
)
utils::write.csv(behavior_trials, file.path(out_dir, paste0(tag, "_behavior_trials_60.csv")), row.names = FALSE, fileEncoding = "UTF-8")
utils::write.csv(subject_index, file.path(out_dir, paste0(tag, "_subject_index.csv")), row.names = FALSE, fileEncoding = "UTF-8")
utils::write.csv(build_qc, file.path(out_dir, paste0(tag, "_build_qc.csv")), row.names = FALSE, fileEncoding = "UTF-8")

cat("Built group MAT successfully:\n", mat_out, "\n", sep = "")
cat("Subjects: ", paste(subjects, collapse = ", "), "\n", sep = "")
cat("Dimensions of result: ", paste(dim(result), collapse = " x "), " [subject x trial x variable]\n", sep = "")
print(build_qc, row.names = FALSE)
