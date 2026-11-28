# Review of the v2 spatial ignition model against v1 (IGNITION-CHANGE.md, step 5 GATE).
#
# 1. Posterior GP fields (mean, SD, P(field > 0)) by cause, with the ignition points.
# 2. Relative ignition intensity per cell, v1 vs v2 (average VFI over years), as the
#    share of each cause's ignitions a cell receives, times the number of cells
#    (1 = landscape average).
# 3. Conditional effects of tfi (also on the elevation scale, northing = 0), VFI and
#    distances, v1 vs v2, as relative intensity.
# 4. sigma: prior vs posterior; does the human field compete with tfi?
#
# Reads: everything fit.R reads (its data preparation; no fitting),
#        files/ignition/ignition_model_samples.rds (v1),
#        files/ignition_v2/{ignition_model_samples,ignition_gp_basis}.rds (v2)
# Writes: data_private/ignition_v2/review/ (private: the maps show ignition points)
# Runtime: about 2 minutes.

fit_lines <- readLines(file.path("ignition_escape", "fit.R"))
stop_at <- grep("^# Soft-clipped tfi and GP basis", fit_lines)[1] - 1
eval(parse(text = fit_lines[1:stop_at]))
library(patchwork)

out_dir <- file.path("data_private", "ignition_v2", "review")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

m1 <- readRDS(file.path("files", "ignition", "ignition_model_samples.rds"))
m2 <- readRDS(file.path("files", "ignition_v2", "ignition_model_samples.rds"))
gb <- readRDS(file.path("files", "ignition_v2", "ignition_gp_basis.rds"))
tfi_50 <- gb$tfi_50

B <- PredictMat(gb$sm, pop[, c("x", "y")]) / gb$scale
bh <- as.matrix(m2, "beta_h"); bl <- as.matrix(m2, "beta_l")
ndraws <- 500
set.seed(2)
dr2 <- sample(nrow(bh), ndraws)
Fh <- B %*% t(bh[dr2, ]); Fl <- B %*% t(bl[dr2, ])   # cells x draws

pnnh_df <- as.data.frame(geom(pnnh))
pts <- ig |> mutate(cause_lab = c("human", "lightning", "unknown")[cause_num])
outline <- geom_path(data = pnnh_df, aes(x, y, group = interaction(part, hole)),
                     inherit.aes = FALSE, linewidth = 0.2)
# the background is a ~22k-cell sample, so maps are binned to 1 km means to be legible
bin1k <- function(d, ...) d |>
  mutate(x = floor(x / 1000) * 1000 + 500, y = floor(y / 1000) * 1000 + 500) |>
  group_by(x, y, ...) |> summarise(across(where(is.numeric), mean), .groups = "drop")
map_theme <- list(coord_equal(), theme_void(), theme(legend.position = "bottom",
                  legend.key.width = unit(1, "cm"), plot.title = element_text(size = 10)))

# 1. fields ---------------------------------------------------------------------
fld <- bind_rows(
  tibble(x = pop$x, y = pop$y, cause = "human", mean = rowMeans(Fh),
         sd = apply(Fh, 1, sd), p_pos = rowMeans(Fh > 0)),
  tibble(x = pop$x, y = pop$y, cause = "lightning", mean = rowMeans(Fl),
         sd = apply(Fl, 1, sd), p_pos = rowMeans(Fl > 0)))
pts_c <- bind_rows(pts |> filter(cause_num == 1) |> mutate(cause = "human"),
                   pts |> filter(cause_num == 2) |> mutate(cause = "lightning"))
fmap <- function(v, title, sc, with_pts = FALSE) {
  p <- ggplot(fld_b, aes(x, y)) + geom_tile(aes(fill = .data[[v]]), width = 1000, height = 1000) +
    outline + facet_wrap(~ cause) + sc + map_theme + labs(title = title)
  if (with_pts) p <- p + geom_point(data = pts_c, aes(x, y), size = 0.6, shape = 1)
  p
}
fld_b <- bin1k(fld, cause)
lim <- max(abs(fld_b$mean))
p_f <- fmap("mean", "Posterior mean of the GP field (log scale; points: known-cause ignitions)",
            scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B",
                                 limits = c(-lim, lim), name = "field"), TRUE) /
  fmap("sd", "Posterior SD of the field", scale_fill_viridis_c(name = "SD")) /
  fmap("p_pos", "P(field > 0)", scale_fill_gradient2(low = "#2166AC", mid = "white",
       high = "#B2182B", midpoint = 0.5, limits = c(0, 1), name = "prob"))
ggsave(file.path(out_dir, "field_posterior.png"), p_f, width = 18, height = 30,
       units = "cm", dpi = 200, bg = "white")

# 2. relative intensity v1 vs v2 --------------------------------------------------
vfi_bar <- rowMeans(X_pop_fi[, "vfi", ])
tfi_pop <- pop$tfi
rel_int <- function(model) {
  if (model == "v1") {
    d <- as.matrix(m1, c("c_vfi_h", "c_vfi_l", "c_tfi_h", "c_tfi_l", "c_dist_h", "c_dist_r"))
    d <- d[sample(nrow(d), ndraws), ]
    eh <- outer(vfi_bar, d[, "c_vfi_h"]) + outer(tfi_pop, d[, "c_tfi_h"]) +
          outer(pop$dhz, d[, "c_dist_h"]) + outer(pop$drz, d[, "c_dist_r"])
    el <- outer(vfi_bar, d[, "c_vfi_l"]) + outer(tfi_pop, d[, "c_tfi_l"])
  } else {
    d <- as.matrix(m2, c("c_vfi_h", "c_vfi_l", "c_tfi_h", "c_tfi_l", "c_dist_h", "c_dist_r"))[dr2, ]
    tt <- function(b) plogis(outer(tfi_pop - tfi_50, b), log.p = TRUE)
    eh <- outer(vfi_bar, d[, "c_vfi_h"]) + tt(d[, "c_tfi_h"]) +
          outer(pop$dhz, d[, "c_dist_h"]) + outer(pop$drz, d[, "c_dist_r"]) + Fh
    el <- outer(vfi_bar, d[, "c_vfi_l"]) + tt(d[, "c_tfi_l"]) + Fl
  }
  norm <- function(e) { p <- exp(sweep(e, 2, apply(e, 2, max))); sweep(p, 2, colSums(p), "/") }
  n <- nrow(pop)
  bind_rows(tibble(x = pop$x, y = pop$y, model = model, cause = "human",
                   rel = rowMeans(norm(eh)) * n),
            tibble(x = pop$x, y = pop$y, model = model, cause = "lightning",
                   rel = rowMeans(norm(el)) * n))
}
set.seed(3)
ri <- bind_rows(rel_int("v1"), rel_int("v2"))
# linear (raw) scale, one per cause (human reaches ~100, lightning ~10), shared by v1 and
# v2 within a cause, capped at the 99.5th percentile of the 1 km means
ri_b <- bin1k(ri, model, cause)
ri_map <- function(cs) {
  d <- filter(ri_b, cause == cs)
  cap <- quantile(d$rel, 0.995)
  ggplot(d, aes(x, y)) +
    geom_tile(aes(fill = pmin(rel, cap)), width = 1000, height = 1000) + outline +
    facet_wrap(~ model, nrow = 1) +
    scale_fill_viridis_c(option = "inferno", limits = c(0, cap),
                         name = sprintf("relative intensity, %s\n(1 = average cell; capped at %.0f)",
                                        cs, cap)) +
    map_theme + labs(title = cs)
}
p_ri <- (ri_map("human") | ri_map("lightning")) +
  plot_annotation(title = "Ignition intensity per cell relative to the landscape average (mean VFI over years), linear scale")
ggsave(file.path(out_dir, "relative_intensity_v1_v2.png"), p_ri, width = 36, height = 18,
       units = "cm", dpi = 200, bg = "white")

# share of each cause's ignitions in the top 10% of cells, by model
conc <- ri |> group_by(model, cause) |>
  summarise(share_top10 = sum(sort(rel, decreasing = TRUE)[1:ceiling(n() / 10)]) / sum(rel),
            .groups = "drop")

# 2b. v1 vs v2 intensity, cell by cell, inside the park -----------------------------
# a 1e4-cell subsample of the background inside PNNH; binned 2D counts (cheap) on log10
in_park <- is.related(vect(pop[, c("x", "y")], geom = c("x", "y"), crs = crs(pnnh)),
                      pnnh, "intersects")
set.seed(4)
cells <- sample(which(in_park), min(1e4, sum(in_park)))
ri_w <- ri |> mutate(cell = rep(seq_len(nrow(pop)), 4)) |> filter(cell %in% cells) |>
  select(cell, model, cause, rel) |> pivot_wider(names_from = model, values_from = rel)
# the human axis spans ~25 orders of magnitude (road distance), so the full-range
# correlation is dominated by cells that never ignite; the zoom keeps cells above
# 0.01 x average in either model (they hold nearly all the ignitions)
ri_w <- bind_rows(mutate(ri_w, view = "all cells"),
                  ri_w |> filter(pmax(v1, v2) > 0.01) |> mutate(view = "cells > 0.01 in v1 or v2"))
ri_cor <- ri_w |> group_by(view, cause) |>
  summarise(r = cor(log10(v1), log10(v2)), r_nat = cor(v1, v2), n = n(),
            mass_v1 = sum(v1) / sum(ri_w$v1[ri_w$view == "all cells" & ri_w$cause == cause[1]]),
            .groups = "drop") |>
  mutate(lab = sprintf("n = %d\ncor log = %.2f\ncor natural = %.2f", n, r, r_nat))
p_sc <- ggplot(ri_w, aes(v1, v2)) +
  geom_bin_2d(bins = 60) +
  geom_abline(slope = 1, intercept = 0, linetype = "dashed") +
  geom_text(data = ri_cor, aes(label = lab), x = -Inf, y = Inf, hjust = -0.05, vjust = 1.2,
            size = 2.8) +
  facet_wrap(view ~ cause, scales = "free", nrow = 2) + scale_x_log10() + scale_y_log10() +
  scale_fill_viridis_c(trans = "log10", name = "cells") +
  labs(x = "relative intensity, v1", y = "relative intensity, v2",
       title = sprintf("Relative ignition intensity per cell, v2 against v1 (%d cells inside PNNH)",
                       length(cells)),
       subtitle = "Posterior mean over draws, mean VFI over years, 1 = average cell; dashed: 1:1") +
  theme_bw()
ggsave(file.path(out_dir, "relative_intensity_v1_vs_v2_scatter.png"), p_sc, width = 20,
       height = 20, units = "cm", dpi = 200, bg = "white")
cat("\ncell-by-cell correlation of relative intensity, v1 vs v2 (inside PNNH):\n")
print(ri_cor[, c("view", "cause", "n", "r", "r_nat", "mass_v1")])

# 3. conditional effects ------------------------------------------------------------
# relative intensity against the landscape mean of the term (so curves are comparable)
cond <- function(var, grid, f1, f2, scale_lab, transform = identity) {
  one <- function(m, f, model, draws) {
    d <- as.matrix(m, c("c_vfi_h", "c_vfi_l", "c_tfi_h", "c_tfi_l", "c_dist_h", "c_dist_r"))[draws, ]
    map_dfr(c("human", "lightning"), function(cs) {
      g <- f(grid, d, cs, TRUE); b <- f(NULL, d, cs, FALSE)   # grid x draws; reference
      r <- exp(sweep(g, 2, b))
      tibble(var = var, model = model, cause = cs, x = transform(grid),
             mid = apply(r, 1, median), lo = apply(r, 1, quantile, 0.05),
             hi = apply(r, 1, quantile, 0.95))
    })
  }
  bind_rows(one(m1, f1, "v1", sample(nrow(as.matrix(m1, "c_vfi_h")), ndraws)),
            one(m2, f2, "v2", dr2))
}
# f(grid, draws, cause, on_grid): log-intensity of the term on the grid, or its log
# landscape mean (log mean exp over the background) as the reference
lme <- function(E) apply(E, 2, function(e) max(e) + log(mean(exp(e - max(e)))))
k <- function(cs, p) paste0(p, if (cs == "human") "_h" else "_l")
tfi_v1 <- function(gr, d, cs, on) { b <- d[, k(cs, "c_tfi")]
  if (on) outer(gr, b) else lme(outer(tfi_pop, b)) }
tfi_v2 <- function(gr, d, cs, on) { b <- d[, k(cs, "c_tfi")]
  f <- function(v) plogis(outer(v - tfi_50, b), log.p = TRUE)
  if (on) f(gr) else lme(f(tfi_pop)) }
vfi_f <- function(gr, d, cs, on) { b <- d[, k(cs, "c_vfi")]
  if (on) outer(gr, b) else lme(outer(vfi_bar, b)) }
tfi_grid <- seq(min(tfi_pop), max(tfi_pop) + 0.7, length.out = 100)  # beyond the max: the ring
elev_of_tfi <- function(t) (t * fi_params$tfi_sd + fi_params$tfi_mean) / fi_params$b_elev_ori
ce <- bind_rows(
  cond("tfi (elevation, northing = 0, m)", tfi_grid, tfi_v1, tfi_v2, "", elev_of_tfi),
  cond("VFI (mean over years)", seq(min(vfi_bar), max(vfi_bar), length.out = 100),
       vfi_f, vfi_f, ""))
p_ce <- ggplot(ce, aes(x, mid, colour = model, fill = model)) +
  geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.2, colour = NA) + geom_line() +
  geom_vline(data = tibble(var = "tfi (elevation, northing = 0, m)",
                           x = elev_of_tfi(c(tfi_50))), aes(xintercept = x),
             linetype = "dashed", inherit.aes = FALSE) +
  facet_grid(cause ~ var, scales = "free") + scale_y_log10() +
  scale_colour_manual(values = c(v1 = "grey40", v2 = "#D55E00")) +
  scale_fill_manual(values = c(v1 = "grey40", v2 = "#D55E00")) +
  labs(x = NULL, y = "relative intensity (1 = landscape mean of the term)",
       title = "Conditional effects, median and 90% interval",
       subtitle = "Dashed: tfi_50 (max background tfi). The tfi grid runs past it, into the ring's range.") +
  theme_bw()
ggsave(file.path(out_dir, "conditional_effects_v1_v2.png"), p_ce, width = 22, height = 14,
       units = "cm", dpi = 200, bg = "white")

# 4. sigma prior vs posterior, competition with tfi --------------------------------
sg <- as.data.frame(as.matrix(m2, c("sigma_h", "sigma_l", "c_tfi_h", "c_tfi_l",
                                    "c_vfi_h", "c_dist_h", "c_dist_r")))
xs <- seq(0, 4, length.out = 300)
p_sig <- sg |> pivot_longer(c(sigma_h, sigma_l)) |>
  ggplot(aes(value)) + geom_density(fill = "#D55E00", alpha = 0.3) +
  geom_line(data = tibble(value = xs, d = 2 * dnorm(xs, 0, 0.75)), aes(value, d),
            linetype = "dashed") +
  facet_wrap(~ name) + labs(x = "field marginal SD", y = "density",
                            title = "sigma: posterior (filled) vs HN(0.75) prior (dashed)") + theme_bw()
ggsave(file.path(out_dir, "sigma_prior_posterior.png"), p_sig, width = 18, height = 8,
       units = "cm", dpi = 200, bg = "white")

cat("\nposterior correlations with sigma_h:\n")
print(round(cor(sg)[c("sigma_h", "c_tfi_h"), ], 2))
cat("\ncorrelation over cells between the posterior-mean field and the covariates:\n")
print(round(sapply(c(human = "human", lightning = "lightning"), function(cs) {
  f <- fld$mean[fld$cause == cs]
  c(tfi = cor(f, tfi_pop), vfi = cor(f, vfi_bar), dhz = cor(f, pop$dhz), drz = cor(f, pop$drz))
}), 2))
cat("\nshare of ignitions in the top 10% of cells:\n"); print(conc)
cat("\nfield range (posterior mean), by cause:\n")
print(fld |> group_by(cause) |> summarise(min = min(mean), max = max(mean),
                                          sd_over_cells = sd(mean)))
cat("written to", out_dir, "\n")
