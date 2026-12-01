# Thesis run vs a regime run (IGNITION-CHANGE.md, step 9): maps side by side and annual burned
# proportion of the park by experiment.
#
#   REGIME_NAME   run folder under regime_runs/ (required; needs regime_maps.R run before, for the tifs)
#
# Maps: one row per experiment, thesis left, new run right, annual burn probability (%), linear,
#   150 m means over burnable cells, park + 10 km buffer. Colour scale shared within the row
#   (thesis and new), different between rows; capped at the 99.9 % quantile of the row's two maps.
# Burned proportion: mean over seasons with a 95 % bootstrap interval (2000 resamples of seasons),
#   computed the same way for both runs. The thesis figure showed the mean of a beta-binomial model
#   (burn_prop_model.rds) with its 95 % HDI; those are printed next to the raw means as a check.
#
# Reads: files/fire_regime_simulation/burn_prob_map-*.tif, burn_prop_distribution_merged.rds,
#   burn_prop_model.rds; regime_runs/<name>/maps/burn_prob_*.tif, <experiment>/batch_XX.rds
# Writes to regime_runs/<name>/maps/: compare_thesis_maps.{pdf,png}, compare_thesis_points.png,
#   compare_thesis_bars.png, compare_thesis_burned_proportion.csv; and
#   regime_runs/<name>/season_burned_prop.csv (one row per season; delete it to recompute)
# Runtime: ~5 min (most of it reading batches and drawing the maps)

library(tidyverse)
library(terra)
library(patchwork)
library(viridis)

run_name <- Sys.getenv("REGIME_NAME")
if(run_name == "") stop("set REGIME_NAME")
run_dir <- file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name)
old_dir <- file.path("files", "fire_regime_simulation")
out_dir <- file.path(run_dir, "maps")

scens <- c("ssp126", "ssp245", "ssp370", "ssp585")
sc_names <- c("SSP1-2.6", "SSP2-4.5", "SSP3-7.0", "SSP5-8.5")
exps <- tibble(
  exp = c("2000_modern", paste0(rep(c("2040_", "2090_"), each = 4), scens)),
  exp_old = c("modern", exp[-1]),
  period = factor(c("1999-2022", rep(c("2040-2049", "2090-2099"), each = 4))),
  scenario = factor(c("Modern", sc_names, sc_names), levels = c("Modern", sc_names)),
  label = trimws(paste(period, ifelse(scenario == "Modern", "", as.character(scenario)))))
ver_lev <- c("Thesis", "New (v2)")

land_rast <- rast(file.path("data", "pnnh_images", "pnnh_data_spread_buffered_30m.tif"))[[1]]
veg <- readRDS(file.path("data", "pnnh_images",
                         "pnnh_spread_landscape_urban-nonburnable.rds"))[, , "veg"]
burnable <- as.vector(t(veg)) != 99     # terra cells run by row
rm(veg); invisible(gc())
pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- project(pnnh[pnnh$nombre == "Nahuel Huapi", ], "EPSG:5343")
pnnh_buff <- project(vect(file.path("data", "protected_areas", "pnnh_buff_10000.shp")),
                     "EPSG:5343")
in_park <- !is.na(values(rasterize(pnnh, land_rast), mat = FALSE))
n_park_burnable <- sum(in_park & burnable)
ncol_l <- ncol(land_rast)

# Burned proportion by season ---------------------------------------------

sfile <- file.path(run_dir, "season_burned_prop.csv")
if(file.exists(sfile)) {
  new <- read_csv(sfile, show_col_types = FALSE)
} else {
  new <- map_dfr(exps$exp, function(e) {
    message("reading ", e)
    ff <- list.files(file.path(run_dir, e), "^batch_\\d+\\.rds$", full.names = TRUE)
    bc <- unlist(lapply(ff, function(f) sapply(readRDS(f), function(s)
      sum(vapply(s$burned_ids_list, function(b)
        sum(in_park[(b[1, ] - 1) * ncol_l + b[2, ]]), numeric(1))))))
    tibble(exp = e, burned_prop = bc / n_park_burnable)
  })
  write_csv(new, sfile)
}
old <- readRDS(file.path(old_dir, "burn_prop_distribution_merged.rds")) |>
  mutate(exp = ifelse(experiment == "modern_modern", "2000_modern", as.character(experiment))) |>
  select(exp, burned_prop)
seasons <- bind_rows(mutate(old, version = "Thesis"), mutate(new, version = "New (v2)"))

boot_ci <- function(x, B = 2000) quantile(replicate(B, mean(sample(x, replace = TRUE))),
                                          c(0.025, 0.975), names = FALSE)
set.seed(1)
bp <- seasons |> group_by(version, exp) |>
  summarise(n = n(), mean = mean(burned_prop) * 100, ci = list(boot_ci(burned_prop) * 100),
            median = median(burned_prop) * 100, q95 = quantile(burned_prop, 0.95) * 100,
            max = max(burned_prop) * 100, .groups = "drop") |>
  mutate(lower = map_dbl(ci, 1), upper = map_dbl(ci, 2), ci = NULL) |>
  left_join(exps, by = "exp") |>
  mutate(version = factor(version, ver_lev), label = factor(label, exps$label)) |>
  arrange(version, label)
stopifnot(nrow(bp) == 18, all(bp$n == 2000))
write_csv(bp, file.path(out_dir, "compare_thesis_burned_proportion.csv"))

# check: thesis beta-binomial means vs the raw means used here (the model's fixed effects)
fe <- brms::fixef(readRDS(file.path(old_dir, "burn_prop_model.rds")))[, "Estimate"]
mu_bb <- plogis(fe["Intercept"] +
                  c(0, fe[paste0("experiment", exps$exp[-1])])) * 100
print(as.data.frame(bp |> filter(version == "Thesis") |> select(label, mean, lower, upper) |>
                      mutate(thesis_model_mean = mu_bb)), digits = 3)
print(as.data.frame(bp |> select(version, label, mean, lower, upper, median, q95, max)), digits = 3)

theme_set(theme_classic())
nice <- theme(panel.grid.major.y = element_line(linewidth = 0.25, colour = "gray80"),
              strip.background = element_rect(fill = "white", colour = "white"),
              strip.text = element_text(size = 11))

# points + lineranges, both runs, linear and log axis
pd <- position_dodge(width = 0.5)
pts <- function(logy) {
  p <- ggplot(bp, aes(scenario, mean, ymin = lower, ymax = upper, colour = version)) +
    geom_linerange(position = pd, linewidth = 0.7) + geom_point(position = pd, size = 2) +
    facet_grid(~ period, scales = "free_x", space = "free_x") +
    scale_colour_manual(values = c("Thesis" = "gray45", "New (v2)" = "#D1495B"), name = NULL) +
    labs(x = NULL, y = "Annual burned proportion (%)") + nice
  if(logy) p + scale_y_log10(breaks = c(0.1, 0.2, 0.5, 1, 2, 5)) + labs(subtitle = "log axis") else
    p + expand_limits(y = 0) + labs(subtitle = "linear axis")
}
ggsave(file.path(out_dir, "compare_thesis_points.png"),
       pts(FALSE) / pts(TRUE) + plot_layout(guides = "collect"),
       width = 22, height = 20, units = "cm", dpi = 250, bg = "white")

# the thesis barplot, one panel per version
ww <- 0.9
pb <- ggplot(bp, aes(period, mean, ymin = lower, ymax = upper, colour = scenario, fill = scenario)) +
  geom_bar(stat = "identity", position = position_dodge2(width = ww, preserve = "single"),
           linewidth = 0.3, alpha = 0.6, width = ww) +
  geom_linerange(position = position_dodge2(width = ww, preserve = "single")) +
  scale_color_viridis(option = "C", discrete = TRUE, end = 0.8, name = "Climate\nscenario") +
  scale_fill_viridis(option = "C", discrete = TRUE, end = 0.8, name = "Climate\nscenario",
                     alpha = 0.5) +
  facet_wrap(vars(version)) +
  scale_y_continuous(expand = expansion(c(0, 0.05))) +
  labs(x = "Period", y = "Annual burned proportion (%)") + nice
ggsave(file.path(out_dir, "compare_thesis_bars.png"), pb, width = 24, height = 10, units = "cm",
       dpi = 250, bg = "white")

# Maps --------------------------------------------------------------------

coarse <- function(f) {
  r <- rast(f)
  stopifnot(compareGeom(r, land_rast))
  v <- values(r, mat = FALSE); v[!burnable] <- NA
  r <- setValues(r, v * 100); names(r) <- "bp"
  aggregate(r, 5, mean, na.rm = TRUE) |> mask(pnnh_buff) |> as.data.frame(xy = TRUE)
}
path_df <- function(v) as.data.frame(geom(v))
park_df <- path_df(pnnh); buff_df <- path_df(pnnh_buff)
one_map <- function(d, tp, ttl, legend, cap_note) {
  ggplot(d, aes(x, y)) + geom_raster(aes(fill = pmin(bp, tp))) +
    geom_path(data = park_df, aes(group = interaction(geom, part, hole)), linewidth = 0.3) +
    geom_path(data = buff_df, aes(group = interaction(geom, part, hole)), linewidth = 0.3,
              colour = "gray30") +
    scale_fill_viridis(option = "F", begin = 1, end = 0.1, limits = c(0, tp),
                       name = paste0("%\n", cap_note)) +
    coord_equal(expand = FALSE) + labs(title = ttl) + theme_void(base_size = 14) +
    theme(legend.position = if(legend) "right" else "none",
          legend.key.height = unit(1.6, "cm"), plot.title = element_text(hjust = 0.5),
          plot.margin = margin(4, 4, 4, 4, "mm"))
}
pm <- function(v, i) bp$mean[bp$version == v & bp$exp == exps$exp[i]]
plots <- list()
for(i in seq_len(nrow(exps))) {
  message("map ", exps$label[i])
  a <- coarse(file.path(old_dir, paste0("burn_prob_map-", exps$exp_old[i], ".tif")))
  b <- coarse(file.path(out_dir, paste0("burn_prob_", exps$exp[i], ".tif")))
  tp <- quantile(c(a$bp, b$bp), 0.999, names = FALSE)
  mx <- max(a$bp, b$bp)
  note <- sprintf("(cap %.2f,\nmax %.2f)", tp, mx)
  plots <- c(plots, list(
    one_map(a, tp, sprintf("%s: thesis (park mean %.2f %%)", exps$label[i], pm("Thesis", i)),
            FALSE, note),
    one_map(b, tp, sprintf("%s: new v2 (park mean %.2f %%)", exps$label[i], pm("New (v2)", i)),
            TRUE, note)))
}
big <- wrap_plots(plots, ncol = 2)
ggsave(file.path(out_dir, "compare_thesis_maps.pdf"), big, width = 34, height = 9 * 25,
       units = "cm", limitsize = FALSE, bg = "white")
ggsave(file.path(out_dir, "compare_thesis_maps.png"), big, width = 34, height = 9 * 25,
       units = "cm", dpi = 200, limitsize = FALSE, bg = "white")
message("written to ", out_dir)
