// 文件名: R1.stan
// 描述: 方向性棘轮RW模型 — 学习率方向由先验p0决定
//       若 p0 <= 0.5: 正向棘轮 (仅在中奖时大幅更新, lr_neg≈0)
//       若 p0 >  0.5: 反向棘轮 (仅在未中奖时大幅更新, lr_pos≈0)
//       棘轮方向始终朝向决策边界 p=0.5

functions {
  real partial_log_lik_lpmf(array[] int seq, int start, int end,
                            array[,] int choice, array[,] int reward,
                            vector p0,
                            vector lr_pos, vector lr_neg,
                            vector tau, int nTrials) {
    real p_log_lik = 0;
    int slice_len = end - start + 1;
    for (i in 1:slice_len) {
      int s = seq[i];
      real z = logit(p0[s]);
      for (t in 1:nTrials) {
        real eta = tau[s] * z;
        p_log_lik += bernoulli_logit_lpmf(choice[t, s] | eta);
        real p  = inv_logit(z);
        real pe = reward[t, s] - p;
        real a_used = (reward[t, s] == 1) ? lr_pos[s] : lr_neg[s];
        z += a_used * pe;
      }
    }
    return p_log_lik;
  }
}

data {
  int<lower=1> nSubjects;
  int<lower=1> nTrials;
  array[nTrials, nSubjects] int<lower=0, upper=1> choice;
  array[nTrials, nSubjects] int<lower=0, upper=1> reward;
  array[1, nSubjects] real<lower=0, upper=1> mean_p;
  real<lower=0> eps;  // suppressed LR (small fixed value)
}

transformed data {
  vector<lower=0, upper=1>[nSubjects] p0;
  array[nSubjects] int seq;
  // ratchet direction: +1 = upward (lr_pos active), -1 = downward (lr_neg active)
  array[nSubjects] int<lower=0, upper=1> is_upward;

  for (s in 1:nSubjects) {
    p0[s] = mean_p[1, s];
    seq[s] = s;
    is_upward[s] = (p0[s] <= 0.5) ? 1 : 0;
  }
}

parameters {
  // group-level
  real lr_mu_raw;
  real tau_mu_raw;
  real<lower=0> lr_sd_raw;
  real<lower=0> tau_sd_raw;

  // subject-level
  vector[nSubjects] lr_raw;
  vector[nSubjects] tau_raw;
}

transformed parameters {
  vector<lower=0, upper=1>[nSubjects] lr;
  vector<lower=0, upper=3>[nSubjects] tau;
  vector<lower=0, upper=1>[nSubjects] lr_pos;
  vector<lower=0, upper=1>[nSubjects] lr_neg;

  for (s in 1:nSubjects) {
    lr[s]  = Phi_approx(lr_mu_raw + lr_sd_raw * lr_raw[s]);
    tau[s] = 3 * Phi_approx(tau_mu_raw + tau_sd_raw * tau_raw[s]);

    if (is_upward[s] == 1) {
      // upward ratchet: lr_pos active, lr_neg suppressed
      lr_pos[s] = lr[s];
      lr_neg[s] = eps;
    } else {
      // downward ratchet: lr_neg active, lr_pos suppressed
      lr_pos[s] = eps;
      lr_neg[s] = lr[s];
    }
  }
}

model {
  lr_mu_raw  ~ normal(0, 1);
  tau_mu_raw ~ normal(0, 1);
  lr_sd_raw  ~ normal(0, 1);
  tau_sd_raw ~ normal(0, 1);
  lr_raw     ~ normal(0, 1);
  tau_raw    ~ normal(0, 1);

  target += reduce_sum(partial_log_lik_lpmf, seq, 1,
                       choice, reward, p0, lr_pos, lr_neg, tau, nTrials);
}

generated quantities {
  real<lower=0, upper=1> lr_mu   = Phi_approx(lr_mu_raw);
  real<lower=0, upper=3> tau_mu  = 3 * Phi_approx(tau_mu_raw);

  array[nTrials, nSubjects] real log_lik;
  array[nTrials, nSubjects] real p_time;
  array[nTrials, nSubjects] real lr_used_time;
  array[nTrials, nSubjects] int<lower=0, upper=1> y_pred;

  for (s in 1:nSubjects) {
    real z = logit(p0[s]);
    for (t in 1:nTrials) {
      real eta = tau[s] * z;
      real a_used = (reward[t, s] == 1) ? lr_pos[s] : lr_neg[s];

      log_lik[t, s]      = bernoulli_logit_lpmf(choice[t, s] | eta);
      y_pred[t, s]       = bernoulli_logit_rng(eta);
      p_time[t, s]       = inv_logit(z);
      lr_used_time[t, s] = a_used;

      real p  = inv_logit(z);
      real pe = reward[t, s] - p;
      z += a_used * pe;
    }
  }
}
