# Summary of the regime runs (IGNITION-CHANGE.md, steps 7-8): park burn probability per run and
# experiment, with its Monte Carlo SE across seasons, and (from the modern calibration runs)
# the shift that hits the observed value.
#
# Reads: files/fire_regime_simulation_v2/regime_runs/<name>/settings.rds and
#   <name>/<decade>_<scenario>/batch_XX.rds
# Writes: files/fire_regime_simulation_v2/regime_runs/regime_runs_summary.csv,
#   calibration_shift.png
# Runtime: ~1 min per 500 seasons (reading the batches).

library(tidyverse); theme_set(theme_bw())
library(terra)

runs_dir <- file.path("files", "fire_regime_simulation_v2", "regime_runs")
bp_obs <- 0.0009896007   # observed park burn probability, 1999-2022 (simulate.R bp_ref)

# park mask and burnable cells on the spread landscape grid (as ring_experiment_maps.R)
land_rast <- rast(file.path("data", "pnnh_images", "pnnh_data_spread_buffered_30m.tif"))[[1]]
veg <- readRDS(file.path("data", "pnnh_images",
                         "pnnh_spread_landscape_urban-nonburnable.rds"))[, , "veg"]
stopifnot(all(dim(veg) == dim(land_rast)[1:2]))
burnable <- as.vector(t(veg)) != 99     # terra cells run by row
rm(veg); invisible(gc())
pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- pnnh[pnnh$nombre == "Nahuel Huapi", ]
pnnh <- project(pnnh, "EPSG:5343")
in_park <- !is.na(values(rasterize(pnnh, land_rast), mat = FALSE))
n_park_burnable <- sum(in_park & burnable)
ncol_l <- ncol(land_rast)

# one row per run x experiment (<run>/<decade>_<scenario>/)
runs <- list.dirs(runs_dir, recursive = FALSE, full.names = FALSE)
run_exp <- unlist(lapply(runs, function(rn)
  file.path(rn, list.dirs(file.path(runs_dir, rn), recursive = FALSE, full.names = FALSE))))
summ <- lapply(run_exp, function(re) {
  files <- list.files(file.path(runs_dir, re), pattern = "^batch_\\d+\\.rds$", full.names = TRUE)
  if(length(files) == 0) return(NULL)
  rn <- dirname(re)
  st <- readRDS(file.path(runs_dir, rn, "settings.rds"))
  park_burned <- NULL; ig <- NULL; nfires <- NULL; ha <- NULL
  for(f in files) {
    for(s in readRDS(f)) {
      pb <- 0
      for(b in s$burned_ids_list) pb <- pb + sum(in_park[(b[1, ] - 1) * ncol_l + b[2, ]])
      park_burned <- c(park_burned, pb)
      ig <- rbind(ig, s$ig_count)
      nfires <- c(nfires, length(s$burned_ids_list))
      ha <- c(ha, sum(s$size_fwi_table$size) * 0.09)
    }
  }
  bp_season <- park_burned / n_park_burnable
  tibble(run = rn, experiment = basename(re), shift = st$shift, seasons = length(bp_season),
         bp_park = mean(bp_season), bp_park_se = sd(bp_season) / sqrt(length(bp_season)),
         bp_season_q90 = quantile(bp_season, 0.9), bp_season_max = max(bp_season),
         ig_human = mean(ig[, 1]), ig_lightning = mean(ig[, 2]),
         fires_spread = mean(nfires), ha_burned = mean(ha))
}) |> bind_rows() |> arrange(run, experiment)

write_csv(summ, file.path(runs_dir, "regime_runs_summary.csv"))
cat(sprintf("\nobserved park burn probability 1999-2022: %.5f\n", bp_obs))
print(as.data.frame(summ), digits = 3)

# shift that hits the observed value: log(bp) is close to linear in the shift; weighted
# by the delta-method variance of log(bp)
cal <- filter(summ, experiment == "2000_modern", !grepl("workshop", run))
if(nrow(cal) >= 2) {
  fit <- lm(log(bp_park) ~ shift, data = cal, weights = (bp_park / bp_park_se)^2)
  cf <- coef(fit)
  shift_hat <- (log(bp_obs) - cf[1]) / cf[2]
  cat(sprintf("\nshift hitting the observed burn probability: %.3f (log-linear fit over %d runs)\n",
              shift_hat, nrow(cal)))
  p <- ggplot(cal, aes(shift, bp_park)) +
    geom_hline(yintercept = bp_obs, linetype = "dashed", colour = "red") +
    geom_function(fun = function(x) exp(cf[1] + cf[2] * x), colour = "grey40") +
    geom_pointrange(aes(ymin = bp_park - 2 * bp_park_se, ymax = bp_park + 2 * bp_park_se)) +
    geom_vline(xintercept = shift_hat, linetype = "dotted") +
    scale_y_log10() +
    labs(x = "steps intercept shift", y = "annual park burn probability (mean +- 2 SE)",
         title = sprintf("SMC spread, v2 ignition, flat ring: shift = %.2f hits %.5f",
                         shift_hat, bp_obs))
  ggsave(file.path(runs_dir, "calibration_shift.png"), p, width = 14, height = 10,
         units = "cm", dpi = 200)
}
