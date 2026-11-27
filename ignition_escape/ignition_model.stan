// Ignition model: temporal rate (negative binomial, by cause) + spatial location
// (softmax over the landscape, by cause).
//
// Spatial location model, rebuilt 2026-11 (IGNITION-CHANGE.md, docs/ignition-escape.md
// -> "Modifications to the spatial ignition models"). Per cause c (1 human, 2 lightning):
//
//   log theta_c(s) = c_vfi[c] * vfi(s, year)
//                  + log_inv_logit(c_tfi[c] * (tfi(s) - tfi_50))   // soft-clipped tfi
//                  + B(s) * beta[, c]                              // coarse GP field
//                  + c_dist' * dist(s)                             // human only
//
// - tfi_50 is FIXED data (the max background tfi): the tfi effect is the old exponential
//   below it and saturates above it, so it cannot run away where there are no data.
// - B is an mgcv gp basis (Matern 1.5, fixed range, no linear trend), its penalty is the
//   identity, and it is normalised so that sigma[c] is the field's marginal SD.
//   beta[, c] ~ Normal(0, sigma[c]), non-centred.
// - The likelihood is in log space: log theta_point - log_sum_exp(log theta_point,
//   log theta_land), with theta_land a sum over a background sample of cells.

data {
  // ignition rate model
  int nfort;        // fortnights in the whole study period
  int nfort_both;   // fortnights for both ignition causes
  int nlag;         // lag length for FWI
  int nig;          // ignition types (human, lightning)

  array[nfort, nig + 1] int ig_counts; // 1: human; 2: lightning; 3: unknown
  array[nfort] int condition;          // 1: known, either human or lightning;
                                       // 2: some unknown; 3: only lightning

  matrix[nfort, nlag] fwi_mat;
  real study_area_size;          // km2, to have lambda = rate / (km2 * fort)

  real prior_a_sd;
  real prior_a_mean;
  real prior_b_sd;

  real prior_ls_sd;
  real prior_U_sd;
  real prior_U_mean;

  real prior_phi_a_sd;
  real prior_phi_b_sd;

  // ignition location model
  int npoint; // ignition points
  int nland;  // sampled background cells (fitting extent)
  int ny;     // years, to use the correct NDVI to compute the VFI
  int ndist;  // distance variables (human settlements and roads)
  int nbasis; // columns of the GP basis

  // ignition points
  vector[npoint] vfi_ig;          // VFI of the fire-year before the ignition
  vector[npoint] tfi_ig;
  matrix[npoint, ndist] X_ig_dist;
  matrix[npoint, nbasis] B_ig;

  // background cells
  array[ny] vector[nland] vfi_pop; // the VFI = f(NDVI) varies by year
  vector[nland] tfi_pop;
  matrix[nland, ndist] X_pop_dist;
  matrix[nland, nbasis] B_pop;

  real tfi_50;                     // fixed saturation point of the tfi effect

  array[npoint] int cause;    // cause of each ignition (1 human, 2 lightning, 3 unknown)
  array[npoint] int fort_id;  // fortnight when it occurred
  array[npoint] int year_id;  // year when it occurred

  real prior_c_sd;
  real prior_sigma_sd;        // half-normal SD of the field's marginal SD
}

parameters {
  vector[nig] a_raw;
  vector<lower=0>[nig] b_raw;
  vector<lower=0>[nig] U_raw;
  vector<lower=0>[nig] phi_a_raw;
  vector<lower=0>[nig] phi_b_raw;
  real<lower=0> ls_raw;

  vector<lower=0>[nig] c_vfi_raw;    // VFI effects {human, lightning}
  vector<lower=0>[nig] c_tfi_raw;    // TFI slopes {human, lightning}
  vector<upper=0>[ndist] c_dist_raw; // distance effects, human only

  matrix[nbasis, nig] z_beta;        // GP field, non-centred
  vector<lower=0>[nig] sigma_raw;
}

transformed parameters {
  // ignition rate model
  vector[nig] a = a_raw * prior_a_sd + prior_a_mean;   // intercepts
  vector[nig] b = b_raw * prior_b_sd;                  // FWI slopes
  vector[nig] U = U_raw * prior_U_sd + prior_U_mean;   // igrate upper limits

  vector[nig] phi_a = phi_a_raw * prior_phi_a_sd;      // dispersion
  vector[nig] phi_b = phi_b_raw * prior_phi_b_sd;
  matrix[nfort, nig] phi;

  real ls = ls_raw * prior_ls_sd;                      // FWI temporal corr

  vector[nfort] fwi; // cumulative, weighted
  matrix[nfort, nig] lambda;

  vector[nlag] lag_weights_un; // unnormalized
  vector[nlag] lag_weights;    // time-weights for FWI

  // ignition location model
  vector[nig] c_vfi = c_vfi_raw * prior_c_sd;
  vector[nig] c_tfi = c_tfi_raw * prior_c_sd;
  vector[ndist] c_dist = c_dist_raw * prior_c_sd;
  vector[nig] sigma = sigma_raw * prior_sigma_sd;
  matrix[nbasis, nig] beta;

  matrix[ny, nig] log_theta_land;   // log sums of unnormalised selection probabilities
                                    // over the background, by year and cause
  matrix[npoint, nig] log_theta_point;

  // cumulative FWI
  for (t in 1:nlag)
    lag_weights_un[t] = exp(-((t - 1) / ls) ^ 2); // t-1 to start at zero
  lag_weights = lag_weights_un / sum(lag_weights_un);
  fwi = fwi_mat * lag_weights;

  // lambda and dispersion for ignition rates
  for (i in 1:nig) {
    lambda[, i] = inv_logit(a[i] + b[i] * fwi) * U[i] * study_area_size;
    phi[, i] = phi_a[i] + phi_b[i] * lambda[, i];
  }

  for (c in 1:nig)
    beta[, c] = z_beta[, c] * sigma[c];

  // background: the year-constant part first, then add the VFI of each year
  {
    matrix[nland, nig] static_pop;
    static_pop[, 1] = log_inv_logit(c_tfi[1] * (tfi_pop - tfi_50)) +
                      B_pop * beta[, 1] + X_pop_dist * c_dist;
    static_pop[, 2] = log_inv_logit(c_tfi[2] * (tfi_pop - tfi_50)) +
                      B_pop * beta[, 2];
    for (y in 1:ny)
      for (c in 1:nig)
        log_theta_land[y, c] = log_sum_exp(c_vfi[c] * vfi_pop[y] + static_pop[, c]);
  }

  // ignition points (vfi_ig already holds the year-specific VFI)
  log_theta_point[, 1] = c_vfi[1] * vfi_ig +
                         log_inv_logit(c_tfi[1] * (tfi_ig - tfi_50)) +
                         B_ig * beta[, 1] + X_ig_dist * c_dist;
  log_theta_point[, 2] = c_vfi[2] * vfi_ig +
                         log_inv_logit(c_tfi[2] * (tfi_ig - tfi_50)) +
                         B_ig * beta[, 2];
}

model {
  // Ignition rate model ------------------------------------------------

  // priors
  a_raw ~ std_normal();
  b_raw ~ std_normal();

  phi_a_raw ~ std_normal();
  phi_b_raw ~ std_normal();

  ls_raw ~ std_normal();
  U_raw ~ std_normal();

  // likelihood
  for (i in 1:nfort) {
    // known, human or lightning
    if (condition[i] == 1) {
      ig_counts[i, 1] ~ neg_binomial_2(lambda[i, 1], phi[i, 1]); // human
      ig_counts[i, 2] ~ neg_binomial_2(lambda[i, 2], phi[i, 2]); // lightning
    }

    // some unknown
    if (condition[i] == 2) {
      int nunk = ig_counts[i, 3];
      vector[nunk + 1] ll;
      for (k in 0:nunk) {
        int n_human = ig_counts[i, 1] + k;
        int n_light = ig_counts[i, 2] + (nunk - k);
        ll[k + 1] = neg_binomial_2_lpmf(n_human | lambda[i, 1], phi[i, 1]) +
                    neg_binomial_2_lpmf(n_light | lambda[i, 2], phi[i, 2]);
      }
      target += log_sum_exp(ll); // likelihood marginal to cause
    }

    // known, only lightning
    if (condition[i] == 3) {
      ig_counts[i, 2] ~ neg_binomial_2(lambda[i, 2], phi[i, 2]); // lightning
    }
  }

  // Ignition location model ---------------------------------------------

  // priors
  c_vfi_raw ~ std_normal();
  c_tfi_raw ~ std_normal();
  c_dist_raw ~ std_normal();
  to_vector(z_beta) ~ std_normal();
  sigma_raw ~ std_normal();

  // likelihood
  for (i in 1:npoint) {
    int yy = year_id[i];
    // human- or lightning-caused
    if (cause[i] < 3) {
      int cc = cause[i];
      real lp = log_theta_point[i, cc];
      target += lp - log_sum_exp(lp, log_theta_land[yy, cc]);
    }

    // unknown cause: marginalise with the fortnight's cause proportions
    if (cause[i] == 3) {
      vector[2] like;
      int ff = fort_id[i];
      real lsum = log_sum_exp(log(lambda[ff, 1]), log(lambda[ff, 2]));
      for (k in 1:2) {
        real lp = log_theta_point[i, k];
        like[k] = lp - log_sum_exp(lp, log_theta_land[yy, k]) +
                  log(lambda[ff, k]) - lsum;
      }
      target += log_sum_exp(like);
    }
  }
}

generated quantities {
  real lambda_h = sum(lambda[1:nfort_both, 1]);
  real lambda_l = sum(lambda[1:nfort_both, 2]);
  real human_prop = lambda_h / (lambda_h + lambda_l);

  // names kept from the previous model, so downstream code finds them.
  // NB c_tfi_* is now the slope of the soft-clipped term, not of a linear one.
  real c_vfi_h = c_vfi[1];
  real c_vfi_l = c_vfi[2];
  real c_tfi_h = c_tfi[1];
  real c_tfi_l = c_tfi[2];
  real c_dist_h = c_dist[1]; // dist human settlements
  real c_dist_r = c_dist[2]; // dist roads

  real sigma_h = sigma[1];
  real sigma_l = sigma[2];
  vector[nbasis] beta_h = beta[, 1];
  vector[nbasis] beta_l = beta[, 2];
}
