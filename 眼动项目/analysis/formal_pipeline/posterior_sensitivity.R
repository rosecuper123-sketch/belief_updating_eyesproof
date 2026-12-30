# Exploratory propagation of sampled behavioral posterior states into physiological regressions.
# Across-draw coefficient distribution does NOT by itself give a full physiological credible interval.
args <- commandArgs(trailingOnly=TRUE)
if(length(args)!=2) stop("Rscript posterior_sensitivity.R <fit_dir> <output_dir>")
suppressPackageStartupMessages(library(lme4))
dir.create(args[2],recursive=TRUE,showWarnings=FALSE)
a <- read.csv(file.path(args[1],"analysis_with_latents.csv"),fileEncoding="UTF-8-BOM")
d <- read.csv(file.path(args[1],"latent_draws_subset.csv"),fileEncoding="UTF-8-BOM")
for(nm in c("model_eligible","pupil_primary_include","blink_primary_include","after_break"))
 a[[nm]] <- tolower(as.character(a[[nm]])) %in% c("true","1","t")
a <- subset(a,block_index==4 & model_eligible)
a$trial10 <- (a$trial_in_block-40.5)/10
a$after_break <- as.numeric(a$after_break)
a$subject <- factor(a$subject)
a$log_exposure <- log(a$feedback_blink_exposure_sec)
keys <- c("subject","trial_id")
stopifnot(!anyDuplicated(a[keys]),!anyDuplicated(d[c(keys,"draw")]))
results <- list()
for(i in sort(unique(d$draw))) {
 z <- subset(d, draw==i,select=c(subject,trial_id,w_time))
 stopifnot(nrow(z)==nrow(a))
 z$draw_btw <- ave(z$w_time,z$subject)
 z$draw_cwc <- z$w_time-z$draw_btw
 x <- merge(a,z,by=keys,all.x=TRUE,sort=FALSE)
 stopifnot(!anyNA(x$draw_cwc))
 for(mod in c("pupil","blink")) {
  label <- paste(i,mod,sep="_")
  y <- if(mod=="pupil") subset(x,pupil_primary_include) else subset(x,blink_primary_include & is.finite(log_exposure))
  cov <- "draw_cwc * prior_consistent + draw_btw + trial10 + I(trial10^2) + after_break + choice + rt_cwc + (1 | subject)"
  f <- if(mod=="pupil") paste("feedback_primary_pct ~",cov) else paste("feedback_blink_count ~",cov,"+ offset(log_exposure)")
  y <- y[complete.cases(y[,all.vars(as.formula(f)),drop=FALSE]),]
  if(nrow(y)<30 || length(unique(y$subject))<5) {
    results[[label]] <- data.frame(draw=i,modality=mod,estimate=NA,se=NA,status="small_sample",n=nrow(y)); next
  }
  m <- tryCatch(if(mod=="pupil") lmer(as.formula(f),y,REML=FALSE) else glmer(as.formula(f),y,family=poisson),
                error=function(e)e)
  if(inherits(m,"error")) {results[[label]] <- data.frame(draw=i,modality=mod,estimate=NA,se=NA,status=conditionMessage(m),n=nrow(y)); next}
  co <- coef(summary(m)); term <- "draw_cwc:prior_consistent"
  ok <- term %in% rownames(co)
  status <- if(!ok) "rank_deficient" else if(isSingular(m)) "singular" else if(length(m@optinfo$conv$lme4$messages)) "convergence_review" else "OK"
  results[[label]] <- data.frame(draw=i,modality=mod,estimate=if(ok)co[term,1] else NA,se=if(ok)co[term,2] else NA,status=status,n=nobs(m))
 }
}
r <- do.call(rbind,results)
write.csv(r,file.path(args[2],"posterior_draw_coefficients.csv"),row.names=FALSE)
# Keep failed draws explicit: summarize estimates among successful, never quietly treat failed draws as zero.
s <- do.call(rbind,lapply(split(r,r$modality),function(g){
 v <- g$estimate[g$status=="OK" & is.finite(g$estimate)]
 data.frame(modality=g$modality[1],n_draws=nrow(g),n_ok=length(v),median=if(length(v))median(v) else NA,
            positive_fraction=if(length(v))mean(v>0) else NA,
            q025=if(length(v))quantile(v,.025) else NA,q975=if(length(v))quantile(v,.975) else NA)
}))
write.csv(s,file.path(args[2],"posterior_draw_sensitivity.csv"),row.names=FALSE)
