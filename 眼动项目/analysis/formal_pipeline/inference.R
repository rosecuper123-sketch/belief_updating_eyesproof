# Formal candidate model plan. Run only after QC review and passed M3.1 fitting.
# No p-value-driven predictor selection. Retain errors/singularity/overdispersion for review.
args <- commandArgs(trailingOnly=TRUE)
if(length(args)!=2) stop("Rscript inference.R <analysis_with_latents.csv> <output_dir>")
suppressPackageStartupMessages({library(lme4); library(lmerTest)})
dir.create(args[2],recursive=TRUE,showWarnings=FALSE)
d <- read.csv(args[1], fileEncoding="UTF-8-BOM", stringsAsFactors=FALSE)
for (nm in intersect(c("model_eligible","pupil_primary_include","blink_primary_include","feedback_pair80","mouse_primary_include","decision_pair_valid","decision_subject_pass","after_break"),names(d))) {
  d[[nm]] <- tolower(as.character(d[[nm]])) %in% c("true","1","t")
}
d <- subset(d, block_index==4 & model_eligible==TRUE)
d$subject <- factor(d$subject)
d$trial10 <- (d$trial_in_block-40.5)/10
d$prior_consistent <- as.numeric(d$prior_consistent)
d$after_break <- as.numeric(d$after_break)
# Gate and learning-rate asymmetry are algebraically linked within each person.
# Do not include both as competing predictors; use separate models.
d$consistency_asymmetry <- d$lr_asymmetry_cwc * ifelse(d$p0>.5,1,-1)
# Bias direction explicitly relative to manipulated prior in H1, measured p0 in sensitivity.
d$measured_consistency <- as.numeric(d$reward==as.integer(d$p0>.5))
d$log_exposure <- log(d$feedback_blink_exposure_sec)
out <- list(); audit <- list()
run <- function(label, f, dat, family="gaussian", target="", primary=FALSE) {
  vars <- all.vars(as.formula(f))
  miss <- setdiff(vars,names(dat))
  if(length(miss)) {audit[[label]] <<- data.frame(model=label,n=0,subjects=0,status=paste("missing",paste(miss,collapse=",")),singular=NA,overdispersion=NA); return(NULL)}
  dat <- dat[complete.cases(dat[,vars,drop=FALSE]),,drop=FALSE]
  dat <- droplevels(dat)
  if(nrow(dat)<30 || length(unique(dat$subject))<5) {
    audit[[label]] <<- data.frame(model=label,n=nrow(dat),subjects=length(unique(dat$subject)),status="too_few_observations_or_subjects",singular=NA,overdispersion=NA); return(NULL)
  }
  warns <- c()
  fit <- tryCatch(withCallingHandlers({
    if(family=="gaussian") lmer(as.formula(f),dat,REML=FALSE,
                                  control=lmerControl(optimizer="bobyqa",optCtrl=list(maxfun=200000)))
    else if(family=="poisson") glmer(as.formula(f),dat,family=poisson,
                                      control=glmerControl(optimizer="bobyqa",optCtrl=list(maxfun=200000)))
    else glmer.nb(as.formula(f),dat,control=glmerControl(optimizer="bobyqa",optCtrl=list(maxfun=200000)))
  },warning=function(w){warns <<- c(warns,conditionMessage(w)); invokeRestart("muffleWarning")}),error=function(e)e)
  if(inherits(fit,"error")) {audit[[label]] <<- data.frame(model=label,n=nrow(dat),subjects=length(unique(dat$subject)),status=conditionMessage(fit),singular=NA,overdispersion=NA); return(NULL)}
  sm <- coef(summary(fit)); se <- sm[,2]; pcol <- grep("Pr\\(",colnames(sm),value=TRUE)
  singular <- isSingular(fit); over <- if(family=="gaussian") NA_real_ else sum(residuals(fit,type="pearson")^2)/df.residual(fit)
  conv <- fit@optinfo$conv$lme4$messages
  dropped <- names(attr(getME(fit,"X"),"col.dropped"))
  status <- paste(c(warns,conv,if(length(dropped))paste("rank-deficient:",paste(dropped,collapse=","))),collapse="; ")
  if(!nzchar(status)) status <- "OK"
  out[[label]] <<- data.frame(model=label,family=family,term=rownames(sm),estimate=sm[,1],se=se,
                              ci_low=sm[,1]-1.96*se,ci_high=sm[,1]+1.96*se,p=if(length(pcol)) sm[,pcol[1]] else NA,
                              primary=primary & rownames(sm)==target,review=singular|status!="OK"|(!is.na(over)&over>1.5),n=nrow(dat),subjects=length(unique(dat$subject)))
  audit[[label]] <<- data.frame(model=label,n=nrow(dat),subjects=length(unique(dat$subject)),status=status,singular=singular,overdispersion=over)
  saveRDS(fit,file.path(args[2],paste0(label,".rds")))
  fit
}
pup <- subset(d,pupil_primary_include==TRUE)
bl <- subset(d,blink_primary_include==TRUE & is.finite(log_exposure))
# Primary confirmatory candidate: prior-consistency x evidence gate, controlling trial trends and mid-block break.
# Do not include outcome and prior-consistency together in this one-condition experiment.
cov <- "trial10 + I(trial10^2) + after_break + choice + rt_cwc"
fg <- paste("w_time_cwc * prior_consistent + w_time_btw +",cov)
mp <- run("P1_pupil_gate",paste("feedback_primary_pct ~",fg,"+ (1 + prior_consistent | subject)"),pup,target="w_time_cwc:prior_consistent",primary=TRUE)
mb <- run("B1_blink_gate",paste("feedback_blink_count ~",fg,"+ offset(log_exposure) + (1 + prior_consistent | subject)"),bl,"poisson","w_time_cwc:prior_consistent",TRUE)
if(!is.null(mb)) run("B1_blink_NB",paste("feedback_blink_count ~",fg,"+ offset(log_exposure) + (1 + prior_consistent | subject)"),bl,"nb")
# Sensitivity: random intercept only; not a silent fallback/primary replacement.
run("P1_RI",paste("feedback_primary_pct ~",fg,"+ (1 | subject)"),pup)
run("B1_RI",paste("feedback_blink_count ~",fg,"+ offset(log_exposure) + (1 | subject)"),bl,"poisson")
run("P1_80",paste("feedback_primary_pct ~",fg,"+ (1 | subject)"),subset(pup,feedback_pair80==TRUE))
# Does effective update magnitude explain beyond unsigned PE? Same complete-case data.
cu <- paste("unsigned_pe_cwc + unsigned_update_cwc + unsigned_update_btw + prior_consistent +",cov)
run("P2_pupil_update",paste("feedback_primary_pct ~",cu,"+ (1 | subject)"),pup)
run("B2_blink_update",paste("feedback_blink_count ~",cu,"+ offset(log_exposure) + (1 | subject)"),bl,"poisson")
# Separate substitution for learning-rate asymmetry; not simultaneously with w.
run("P3_asymmetry",paste("feedback_primary_pct ~ consistency_asymmetry * prior_consistent +",cov,"+ (1 | subject)"),pup)
# Pre-choice predictors only (no current outcome or PE). RT and mouse uncertainty are exploratory.
run("M1_mouse_uncertainty", "mouse_opposite_excursion ~ choice_uncertainty_cwc + choice_uncertainty_btw + trial10 + I(trial10^2) + after_break + rt_cwc + (1 | subject)",subset(d,mouse_primary_include==TRUE))
run("M2_RT_uncertainty", "log(rt_sec) ~ choice_uncertainty_cwc + transition_proximity_cwc + trial10 + I(trial10^2) + after_break + (1 | subject)",d)
run("P4_decision_uncertainty", "decision_pct ~ choice_uncertainty_cwc + trial10 + I(trial10^2) + after_break + rt_cwc + (1 | subject)",subset(d,decision_pair_valid==TRUE & decision_subject_pass==TRUE))
# Check whether missing/QC selection depends on the gate or outcome; not a correction by itself.
if(length(unique(d$pupil_primary_include))>1) {
  d$qc_pass_num <- as.integer(d$pupil_primary_include)
  m <- tryCatch(glmer(qc_pass_num ~ w_time_cwc + prior_consistent + trial10 + after_break + (1|subject),d,family=binomial),error=function(e)e)
  capture.output(print(summary(m)),file=file.path(args[2],"pupil_qc_selection.txt"))
}
if(length(out)) {
  tab <- do.call(rbind,out)
  tab$p_holm_primary <- NA_real_
  # Family of two predeclared endpoints, even if one cannot be estimated.
  ix <- which(tab$primary)
  if(length(ix)) tab$p_holm_primary[ix] <- p.adjust(tab$p[ix],method="holm",n=2)
  write.csv(tab,file.path(args[2],"coefficients.csv"),row.names=FALSE)
}
if(length(audit)) write.csv(do.call(rbind,audit),file.path(args[2],"model_audit.csv"),row.names=FALSE)
