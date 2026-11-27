# Prior checks for the spatial ignition rebuild (IGNITION-CHANGE.md, step 1).
#
# Two sets of figures, for Iván to choose the priors before any refit:
#
#   A. The lightning tfi effect: the current exp(b * tfi) against the soft-clipped
#      inv_logit(b * (tfi - tfi_50)), with tfi_50 either FIXED at a few positions
#      (strategy 1) or given a PRIOR centred on the data maximum (strategy 2).
#      Plotted against the tfi distribution of the background sample (fitting extent),
#      the lightning points, and the simulation landscape (PNNH + 10 km), with the share
#      of tfi-only lightning mass that would fall in the buffer under each setting.
#   B. Coarse GP fields (mgcv gp basis, Matérn 1.5, rho = 20 and 30 km) simulated from
#      half-normal priors on sigma, with the basis normalised so sigma is the marginal SD.
#
# Reads: data_private/ignition/{ignition,population}_points_..._data.shp,
#        files/ignition/ignition_model_samples.rds (the CURRENT fit, read only),
#        data/flammability_indices/flammability_indices.rds,
#        data/pnnh_images/pnnh_data_120m_buff_10000.tif, data/protected_areas/apn_limites.shp
# Writes: data_private/ignition_v2/prior_checks/*.png (private: built from ignition points)
# Runtime: about a minute.

library(tidyverse); theme_set(theme_bw())
library(terra)
library(mgcv)
library(patchwork)

out_dir <- file.path("data_private", "ignition_v2", "prior_checks")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

northing_weight <- function(x, a = -5, b = 0.35) plogis(a + b * x)

fi_params <- readRDS(file.path("data", "flammability_indices", "flammability_indices.rds"))
tfi_fun <- function(elevation, aspect, slope) {
  northing <- cos(aspect * pi / 180) * northing_weight(slope)
  tt <- fi_params$b_elev_ori * elevation + fi_params$b_north_ori * northing
  (tt - fi_params$tfi_mean) / fi_params$tfi_sd
}
# elevation at which tfi takes a value on flat ground (northing = 0), for a second axis
tfi_to_elev <- function(tfi) (tfi * fi_params$tfi_sd + fi_params$tfi_mean) / fi_params$b_elev_ori

# Data ---------------------------------------------------------------------

pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- project(pnnh[pnnh$nombre == "Nahuel Huapi", ], "EPSG:5343")

pop_v <- vect(file.path("data_private", "ignition",
                        "population_points_pnnh_bari-kitzberger_data.shp"))
pop_v <- project(pop_v, "EPSG:5343")
pop_v <- pop_v[!is.na(pop_v$veg_focal) & pop_v$veg_focal < 8 &
               !is.na(pop_v$elevation) & !is.na(pop_v$aspect) & !is.na(pop_v$slope), ]
pop <- as.data.frame(pop_v, geom = "XY")
pop$tfi <- tfi_fun(pop$elevation, pop$aspect, pop$slope)

ig <- vect(file.path("data_private", "ignition",
                     "ignition_points_pnnh_bari-kitzberger_data.shp")) |> as.data.frame()
ig <- ig[ig$veg_focal < 8 & complete.cases(ig[, c("elevation", "aspect", "slope")]), ]
ig$tfi <- tfi_fun(ig$elevation, ig$aspect, ig$slope)

land <- rast(file.path("data", "pnnh_images", "pnnh_data_120m_buff_10000.tif"))
# The raster is the bounding RECTANGLE of PNNH + 10 km; the simulated ignition region is the
# 10 km ring (simulate.R masks with pnnh_buff_10000.shp), so mask to it.
pnnh_buff <- project(vect(file.path("data", "protected_areas", "pnnh_buff_10000.shp")), crs(land))
land <- mask(land, pnnh_buff)
inside <- rasterize(pnnh, land, background = 0)
lv <- values(land[[c("veg", "elevation", "aspect", "slope")]])
ld <- data.frame(tfi = tfi_fun(lv[, "elevation"], lv[, "aspect"], lv[, "slope"]),
                 veg = lv[, "veg"], inside = values(inside)[, 1])
ld <- ld[complete.cases(ld) & ld$veg < 8, ]
ld$region <- ifelse(ld$inside == 1, "PNNH", "buffer")

igmod <- readRDS(file.path("files", "ignition", "ignition_model_samples.rds"))
b_draws <- rstan::extract(igmod, "c_tfi_l")[[1]]
b_mean <- mean(b_draws)

tfi_max_pop <- max(pop$tfi)
tfi_max_light <- max(ig$tfi[ig$cause == "lightning"])
area_share_buffer <- mean(ld$region == "buffer")

cat("tfi max: background", round(tfi_max_pop, 2), "| lightning points",
    round(tfi_max_light, 2), "| landscape", round(max(ld$tfi), 2), "\n")
cat("burnable-area share of the buffer (containment ceiling):",
    round(area_share_buffer, 3), "\n")

# A. The tfi effect ---------------------------------------------------------

tfi_seq <- seq(min(ld$tfi), max(ld$tfi), length.out = 400)
tfi_ref <- median(pop$tfi)  # curves are aligned to 0 here (only ratios matter)

log_rel <- function(tfi, b, tfi_50) {
  if (is.infinite(tfi_50)) return(b * (tfi - tfi_ref))
  plogis(b * (tfi - tfi_50), log.p = TRUE) - plogis(b * (tfi_ref - tfi_50), log.p = TRUE)
}

# share of tfi-only lightning mass falling in the buffer, under a global softmax
buffer_mass <- function(b, tfi_50) {
  lw <- log_rel(ld$tfi, b, tfi_50)
  w <- exp(lw - max(lw))
  sum(w[ld$region == "buffer"]) / sum(w)
}

# Strategy 1: tfi_50 fixed
offsets <- c(0, 0.5, 1, 2)
fixed_set <- tibble(
  label = c("current: exp(b tfi)",
            sprintf("tfi_50 = max + %.1f", offsets)),
  tfi_50 = c(Inf, tfi_max_pop + offsets)
)
fixed_set$buffer_share <- sapply(fixed_set$tfi_50, function(t) buffer_mass(b_mean, t))
fixed_set$label_share <- sprintf("%s  (buffer gets %.0f%%)", fixed_set$label,
                                 100 * fixed_set$buffer_share)
curves_fixed <- fixed_set |>
  rowwise() |>
  reframe(label_share, tfi = tfi_seq, lr = log_rel(tfi_seq, b_mean, tfi_50))
curves_fixed$label_share <- factor(curves_fixed$label_share, levels = fixed_set$label_share)

rug_data <- bind_rows(
  tibble(tfi = pop$tfi, what = "background sample (PNNH + 500 m)"),
  tibble(tfi = ig$tfi[ig$cause == "lightning"], what = "lightning ignitions"),
  tibble(tfi = ld$tfi[ld$region == "buffer"], what = "simulation buffer (10 km ring)")
)

ylims <- c(-6, 6)
pA1 <- ggplot(curves_fixed, aes(tfi, lr, colour = label_share)) +
  annotate("rect", xmin = tfi_max_pop, xmax = Inf, ymin = -Inf, ymax = Inf,
           fill = "grey85", alpha = 0.6) +
  geom_line(linewidth = 0.8) +
  geom_vline(xintercept = tfi_max_pop, linetype = "dashed", linewidth = 0.3) +
  scale_colour_manual(values = c("black", "#0072B2", "#009E73", "#E69F00", "#CC79A7")) +
  scale_y_continuous(limits = ylims,
                     sec.axis = sec_axis(~ exp(.), breaks = c(0.01, 0.1, 1, 10, 100),
                                         name = "relative intensity (x)")) +
  scale_x_continuous(sec.axis = sec_axis(~ tfi_to_elev(.), name = "elevation at northing 0 (m)")) +
  labs(x = "tfi (standardised)", y = "log relative intensity (0 at median background tfi)",
       colour = NULL,
       title = "Strategy 1: tfi_50 fixed",
       subtitle = sprintf("b = posterior mean of c_tfi_l (%.2f). Grey: outside the fitting data. Buffer share of burnable area = %.0f%%",
                          b_mean, 100 * area_share_buffer)) +
  theme(legend.position = "inside", legend.position.inside = c(0.02, 0.98),
        legend.justification = c(0, 1), legend.background = element_blank())

pA_rug <- ggplot(rug_data, aes(tfi, fill = what)) +
  geom_density(alpha = 0.4, colour = NA, adjust = 0.8) +
  geom_vline(xintercept = tfi_max_pop, linetype = "dashed", linewidth = 0.3) +
  scale_fill_manual(values = c("grey40", "#D55E00", "#56B4E9")) +
  coord_cartesian(xlim = range(tfi_seq)) +
  labs(x = "tfi (standardised)", y = "density", fill = NULL) +
  theme(legend.position = "bottom")

# Strategy 2: tfi_50 ~ Normal(max, s), b from the current posterior
set.seed(1)
ndraw <- 60
prior_sds <- c(0.25, 0.5, 1)
curves_prior <- map_dfr(prior_sds, function(s) {
  map_dfr(1:ndraw, function(d) {
    t50 <- rnorm(1, tfi_max_pop, s); bb <- sample(b_draws, 1)
    tibble(s = s, draw = d, tfi = tfi_seq, lr = log_rel(tfi_seq, bb, t50),
           buffer_share = buffer_mass(bb, t50))
  })
})
share_lab <- curves_prior |> distinct(s, draw, buffer_share) |>
  group_by(s) |>
  summarise(lab = sprintf("tfi_50 ~ Normal(max, %.2f)\nbuffer share: median %.0f%%, 90%% %.0f-%.0f%%",
                          s[1], 100 * median(buffer_share),
                          100 * quantile(buffer_share, 0.05), 100 * quantile(buffer_share, 0.95)))
curves_prior <- left_join(curves_prior, share_lab, by = "s")
current_line <- tibble(tfi = tfi_seq, lr = log_rel(tfi_seq, b_mean, Inf))

pA2 <- ggplot(curves_prior, aes(tfi, lr, group = draw)) +
  annotate("rect", xmin = tfi_max_pop, xmax = Inf, ymin = -Inf, ymax = Inf,
           fill = "grey85", alpha = 0.6) +
  geom_line(alpha = 0.25, colour = "#0072B2") +
  geom_line(data = current_line, aes(tfi, lr), inherit.aes = FALSE,
            colour = "black", linetype = "dashed") +
  facet_wrap(~ lab, nrow = 1) +
  coord_cartesian(ylim = ylims) +
  labs(x = "tfi (standardised)", y = "log relative intensity",
       title = "Strategy 2: tfi_50 with a prior centred on the data maximum (prior draws; b from the current posterior)",
       subtitle = "Dashed: current unbounded effect. NB the data will pull tfi_50 upward (towards the current model) as far as the prior lets it")

pA <-(pA1 / pA_rug + plot_layout(heights = c(3, 1)))
ggsave(file.path(out_dir, "tfi_effect_strategy1_fixed_log.png"), pA,
       width = 22, height = 20, units = "cm", dpi = 200, bg = "white")
ggsave(file.path(out_dir, "tfi_effect_strategy2_prior_log.png"), pA2,
       width = 30, height = 11, units = "cm", dpi = 200, bg = "white")

# Natural scale: relative intensity, i.e. how many times more likely a cell is to
# receive a lightning ignition than a cell at the median background tfi.
ymax_nat <- 50
pN1 <- ggplot(curves_fixed, aes(tfi, exp(lr), colour = label_share)) +
  annotate("rect", xmin = tfi_max_pop, xmax = Inf, ymin = -Inf, ymax = Inf,
           fill = "grey85", alpha = 0.6) +
  geom_hline(yintercept = 1, linewidth = 0.3, colour = "grey50") +
  geom_line(linewidth = 0.8) +
  geom_vline(xintercept = tfi_max_pop, linetype = "dashed", linewidth = 0.3) +
  scale_colour_manual(values = c("black", "#0072B2", "#009E73", "#E69F00", "#CC79A7")) +
  scale_x_continuous(sec.axis = sec_axis(~ tfi_to_elev(.), name = "elevation at northing 0 (m)")) +
  coord_cartesian(ylim = c(0, ymax_nat)) +
  labs(x = "tfi (standardised)",
       y = "relative intensity (1 = cell at median background tfi)",
       colour = NULL, title = "Strategy 1: tfi_50 fixed (natural scale)",
       subtitle = sprintf("b = posterior mean of c_tfi_l (%.2f). Grey: outside the fitting data. Ring share of burnable area = %.0f%%",
                          b_mean, 100 * area_share_buffer)) +
  theme(legend.position = "inside", legend.position.inside = c(0.02, 0.98),
        legend.justification = c(0, 1), legend.background = element_blank())
ggsave(file.path(out_dir, "tfi_effect_strategy1_fixed.png"),
       pN1 / pA_rug + plot_layout(heights = c(3, 1)),
       width = 22, height = 20, units = "cm", dpi = 200, bg = "white")

pN2 <- ggplot(curves_prior, aes(tfi, exp(lr), group = draw)) +
  annotate("rect", xmin = tfi_max_pop, xmax = Inf, ymin = -Inf, ymax = Inf,
           fill = "grey85", alpha = 0.6) +
  geom_hline(yintercept = 1, linewidth = 0.3, colour = "grey50") +
  geom_line(alpha = 0.25, colour = "#0072B2") +
  geom_line(data = current_line, aes(tfi, exp(lr)), inherit.aes = FALSE,
            colour = "black", linetype = "dashed") +
  facet_wrap(~ lab, nrow = 1) +
  coord_cartesian(ylim = c(0, ymax_nat)) +
  labs(x = "tfi (standardised)", y = "relative intensity",
       title = "Strategy 2: tfi_50 with a prior centred on the data maximum (natural scale)",
       subtitle = "Dashed: current unbounded effect. NB the data will pull tfi_50 upward (towards the current model) as far as the prior lets it")
ggsave(file.path(out_dir, "tfi_effect_strategy2_prior.png"), pN2,
       width = 30, height = 11, units = "cm", dpi = 200, bg = "white")

write_csv(fixed_set |> select(label, tfi_50, buffer_share),
          file.path(out_dir, "tfi_effect_buffer_share.csv"))

# B. GP fields ---------------------------------------------------------------

grid <- aggregate(land$elevation, fact = 8)          # ~1 km over PNNH + 10 km
gxy <- as.data.frame(grid, xy = TRUE, na.rm = TRUE)[, c("x", "y")]
fit_xy <- pop[, c("x", "y")]

k_basis <- 30
build_basis <- function(rho) {
  # m[1] NEGATIVE: mgcv's gp with m[1] > 0 adds a linear trend (two unpenalised
  # directions after absorb.cons); m[1] = -3 is Matern 1.5 without it.
  sm <- smoothCon(s(x, y, bs = "gp", m = c(-3, rho), k = k_basis),
                  data = fit_xy, absorb.cons = TRUE, diagonal.penalty = TRUE)[[1]]
  stopifnot(sm$null.space.dim == 0,
            isTRUE(all.equal(unname(sm$S[[1]]), diag(ncol(sm$X)))))
  scl <- sqrt(mean(rowSums(sm$X^2)))      # sigma = marginal SD over the background
  list(sm = sm, B_grid = PredictMat(sm, gxy) / scl)
}

set.seed(20261127)
ndraw_f <- 4
z_beta <- matrix(rnorm((k_basis - 1) * ndraw_f), k_basis - 1)  # shared across rows
u_sigma <- abs(rnorm(ndraw_f))                                  # shared half-normal draw
sigma_prior_sds <- c(0.25, 0.5, 1)

pnnh_df <- as.data.frame(geom(pnnh))
field_maps <- function(rho) {
  bb <- build_basis(rho)
  dd <- map_dfr(sigma_prior_sds, function(s) map_dfr(1:ndraw_f, function(d) {
    sigma <- s * u_sigma[d]
    tibble(gxy, f = as.vector(bb$B_grid %*% (z_beta[, d] * sigma)),
           prior = sprintf("sigma ~ HN(%.2f)", s),
           draw = sprintf("draw %d: sigma = %.2f", d, sigma))
  }))
  msd <- tibble(gxy, msd = sqrt(rowSums(bb$B_grid^2)))
  list(dd = dd, msd = msd)
}

lim <- 2
for (rho_km in c(20, 30)) {
  fm <- field_maps(rho_km * 1000)
  fm$dd$draw_id <- sub(":.*", "", fm$dd$draw)
  labs_df <- fm$dd |> distinct(prior, draw_id, draw)
  p <- ggplot(fm$dd, aes(x, y, fill = pmax(pmin(f, lim), -lim))) +
    geom_raster() +
    geom_path(data = pnnh_df, aes(x, y, group = interaction(part, hole)),
              inherit.aes = FALSE, linewidth = 0.2) +
    geom_text(data = labs_df, aes(x = -Inf, y = Inf, label = sub(".*: ", "", draw)),
              inherit.aes = FALSE, hjust = -0.1, vjust = 1.5, size = 2.6) +
    facet_grid(prior ~ draw_id) +
    scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B",
                         limits = c(-lim, lim),
                         breaks = log(c(1/6, 1/3, 1/2, 1, 2, 3, 6)) |> pmax(-lim) |> pmin(lim),
                         labels = function(x) sprintf("x%.2g", exp(x)),
                         name = "field\n(factor on\nintensity)") +
    coord_equal() +
    theme_void() +
    theme(strip.text = element_text(size = 9)) +
    labs(title = sprintf("GP field prior draws, Matérn 1.5, rho = %d km, k = %d (same z across rows: rows differ only in sigma)",
                         rho_km, k_basis))
  ggsave(file.path(out_dir, sprintf("gp_fields_rho%dkm.png", rho_km)), p,
         width = 24, height = 22, units = "cm", dpi = 200, bg = "white")

  pm <- ggplot(fm$msd, aes(x, y, fill = msd)) + geom_raster() +
    geom_path(data = pnnh_df, aes(x, y, group = interaction(part, hole)),
              inherit.aes = FALSE, linewidth = 0.2) +
    scale_fill_viridis_c(name = "marginal SD\nper unit sigma") +
    coord_equal() + theme_void() +
    labs(title = sprintf("rho = %d km: how much the field can move, by location", rho_km),
         subtitle = "1 = average over the background sample. Decays outside the fitting extent (PNNH + 500 m)")
  ggsave(file.path(out_dir, sprintf("gp_marginal_sd_rho%dkm.png", rho_km)), pm,
         width = 18, height = 16, units = "cm", dpi = 200, bg = "white")
}

cat("Figures written to", out_dir, "\n")
