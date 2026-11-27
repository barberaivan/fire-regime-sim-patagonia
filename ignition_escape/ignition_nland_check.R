# How much does the background sample size (nland / npop) move the spatial
# ignition estimates? (IGNITION-CHANGE.md, step 3)
#
# The landscape term theta_land = sum_j exp(eta_j) is a Monte Carlo estimate over a
# random subsample of background cells. With the near-delta road kernel it is
# dominated by the few sampled cells nearest a road, so it is noisy and biased low
# (Jensen). Here: fix every parameter at the current posterior mean, profile ONE
# parameter at a time (c_dist_r, c_tfi_l, c_tfi_h) over a grid, and see how the
# profile maximum moves across independent subsamples of size 5e3, 1e4 and 2e4,
# against the reference that uses every available background cell.
#
# Unknown-cause points are marginalised with the GLOBAL posterior-mean human
# proportion instead of the per-fortnight lambda ratio (lambda was not saved),
# which is fine for a noise diagnostic.
#
# Reads: everything fit.R reads (runs its data preparation, lines up to the
#        "Ignition model" section; no fitting), files/ignition/ignition_model_samples.rds
# Writes: data_private/ignition_v2/nland_check/{nland_check.csv, nland_check.png}
# Runtime: a few minutes.

fit_lines <- readLines(file.path("ignition_escape", "fit.R"))
stop_at <- grep("^# Ignition model -+$", fit_lines)[1] - 1
eval(parse(text = fit_lines[1:stop_at]))

out_dir <- file.path("data_private", "ignition_v2", "nland_check")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

igmod <- readRDS(file.path("files", "ignition", "ignition_model_samples.rds"))
pm <- colMeans(as.matrix(igmod, c("c_vfi_h", "c_tfi_h", "c_vfi_l", "c_tfi_l",
                                  "c_dist_h", "c_dist_r", "human_prop")))
psd <- apply(as.matrix(igmod, c("c_tfi_h", "c_tfi_l", "c_dist_r")), 2, sd)

N_all <- nrow(pop)
cat("background cells available (burnable, complete):", N_all, "\n")

# per-year design for the background (X_pop_fi: row x {vfi, tfi} x year)
pop_vfi_y <- X_pop_fi[, "vfi", ]           # N x ny
pop_tfi <- X_pop_fi[, "tfi", 1]
pop_dh <- X_pop_dist[, "dhz"]; pop_dr <- X_pop_dist[, "drz"]

cause <- ig$cause_num; yid <- ig$year_id
ig_vfi <- X_ig_fi[, "vfi"]; ig_tfi <- X_ig_fi[, "tfi"]
ig_dh <- X_ig_dist[, "dhz"]; ig_dr <- X_ig_dist[, "drz"]

loglik <- function(p, ids) {
  # log theta_land per year and cause
  eta_d <- p["c_dist_h"] * pop_dh[ids] + p["c_dist_r"] * pop_dr[ids]
  lth <- sapply(1:ncol(pop_vfi_y), function(y) {
    eh <- p["c_vfi_h"] * pop_vfi_y[ids, y] + p["c_tfi_h"] * pop_tfi[ids] + eta_d
    el <- p["c_vfi_l"] * pop_vfi_y[ids, y] + p["c_tfi_l"] * pop_tfi[ids]
    c(max(eh) + log(sum(exp(eh - max(eh)))), max(el) + log(sum(exp(el - max(el)))))
  })                                                     # 2 x ny
  lp_h <- p["c_vfi_h"] * ig_vfi + p["c_tfi_h"] * ig_tfi +
          p["c_dist_h"] * ig_dh + p["c_dist_r"] * ig_dr
  lp_l <- p["c_vfi_l"] * ig_vfi + p["c_tfi_l"] * ig_tfi
  # log( theta_point / (theta_point + theta_land) )
  lsel_h <- lp_h - pmax(lp_h, lth[1, yid]) - log1p(exp(-abs(lp_h - lth[1, yid])))
  lsel_l <- lp_l - pmax(lp_l, lth[2, yid]) - log1p(exp(-abs(lp_l - lth[2, yid])))
  hp <- p["human_prop"]
  ll <- ifelse(cause == 1, lsel_h,
        ifelse(cause == 2, lsel_l,
               log(hp * exp(lsel_h) + (1 - hp) * exp(lsel_l))))
  sum(ll)
}

grids <- list(
  c_dist_r = seq(pm["c_dist_r"] - 4 * psd["c_dist_r"], pm["c_dist_r"] + 4 * psd["c_dist_r"], length.out = 41),
  c_tfi_l  = seq(pm["c_tfi_l"] - 4 * psd["c_tfi_l"], pm["c_tfi_l"] + 4 * psd["c_tfi_l"], length.out = 41),
  c_tfi_h  = seq(pm["c_tfi_h"] - 4 * psd["c_tfi_h"], pm["c_tfi_h"] + 4 * psd["c_tfi_h"], length.out = 41)
)

profile_max <- function(par, ids) {
  ll <- sapply(grids[[par]], function(v) { p <- pm; p[par] <- v; loglik(p, ids) })
  # refine with a parabola through the 3 points around the grid maximum
  i <- min(max(which.max(ll), 2), length(ll) - 1)
  x <- grids[[par]][(i - 1):(i + 1)]; y <- ll[(i - 1):(i + 1)]
  cf <- coef(lm(y ~ x + I(x^2)))
  unname(-cf[2] / (2 * cf[3]))
}

sizes <- c(5000, 10000, 20000)
sizes <- sizes[sizes < N_all]
R <- 40
set.seed(4815)
ref <- sapply(names(grids), profile_max, ids = 1:N_all)

res <- map_dfr(sizes, function(n) map_dfr(1:R, function(r) {
  ids <- sample.int(N_all, n)
  tibble(n = n, rep = r, par = names(grids),
         mle = sapply(names(grids), profile_max, ids = ids))
}))

summ <- res |>
  group_by(par, n) |>
  summarise(mean_mle = mean(mle), sd_mle = sd(mle), .groups = "drop") |>
  mutate(ref_all = ref[par], bias = mean_mle - ref_all,
         posterior_sd = psd[par],
         sd_over_post_sd = sd_mle / posterior_sd,
         bias_over_post_sd = bias / posterior_sd)
print(as.data.frame(summ), digits = 3)
write_csv(summ, file.path(out_dir, "nland_check.csv"))

p <- ggplot(res, aes(factor(n), mle)) +
  geom_jitter(width = 0.15, alpha = 0.5, size = 1) +
  geom_hline(data = tibble(par = names(ref), ref = ref), aes(yintercept = ref),
             colour = "#D55E00") +
  geom_hline(data = tibble(par = names(ref), pm = pm[names(ref)]), aes(yintercept = pm),
             colour = "grey40", linetype = "dashed") +
  facet_wrap(~ par, scales = "free_y") +
  labs(x = "background sample size", y = "profile maximum",
       title = "Profile maxima across independent background subsamples",
       subtitle = sprintf("Orange: all %d cells. Dashed: current posterior mean (fitted with one fixed 1e4 subsample). Others at posterior mean.", N_all))
ggsave(file.path(out_dir, "nland_check.png"), p, width = 24, height = 10,
       units = "cm", dpi = 200, bg = "white")
cat("written to", out_dir, "\n")
