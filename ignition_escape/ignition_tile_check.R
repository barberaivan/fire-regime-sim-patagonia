# Observed vs expected ignitions per tile (IGNITION-CHANGE.md, step 2).
#
# For each ignition (cause c, fire-year y) the spatial model gives a distribution over
# locations: p(s) = theta_c(s, y) / sum over the background of theta_c. The background
# sample (all ~22k burnable cells of the fitting extent, PNNH + 500 m) stands in for the
# landscape, so the expected number of ignitions in a tile is
#   sum over ignitions of  sum_{j in tile} p(j).
# Compared with the observed count per tile, this shows coarse spatial structure the
# covariates miss (what a GP field is for), and where the model over- or under-places.
#
# Run for the v1 model (no field, linear tfi) and the v2 model (field + soft-clipped tfi).
# Unknown-cause ignitions are split with the posterior-mean human proportion.
#
# Reads: everything fit.R reads (its data preparation; no fitting),
#        files/ignition/ignition_model_samples.rds (v1),
#        files/ignition_v2/{ignition_model_samples,ignition_gp_basis}.rds (v2)
# Writes: data_private/ignition_v2/tile_check/ (private: built from ignition points)
# Runtime: about 2 minutes per model.

models <- c("v1", "v2")
models <- models[c(TRUE, file.exists(file.path("files", "ignition_v2",
                                               "ignition_model_samples.rds")))]
tile_km <- 15
ndraws <- 200

fit_lines <- readLines(file.path("ignition_escape", "fit.R"))
stop_at <- grep("^# Soft-clipped tfi and GP basis", fit_lines)[1] - 1
eval(parse(text = fit_lines[1:stop_at]))
library(patchwork)

out_dir <- file.path("data_private", "ignition_v2", "tile_check")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# tiles ---------------------------------------------------------------------
x0 <- floor(min(pop$x, ig$x) / 1000) * 1000
y0 <- floor(min(pop$y, ig$y) / 1000) * 1000
tile_id <- function(x, y) {
  paste(floor((x - x0) / (tile_km * 1000)), floor((y - y0) / (tile_km * 1000)), sep = "_")
}
pop$tile <- tile_id(pop$x, pop$y)
ig$tile <- tile_id(ig$x, ig$y)
tiles <- sort(unique(pop$tile))
pop_tile <- match(pop$tile, tiles)
ntile <- length(tiles)
n_bg <- tabulate(pop_tile, ntile)

# ignitions by cause and year (unknowns split with human_prop below)
yrs <- sort(unique(ig$year_id))
nyy <- max(ig$year_id)
count_cy <- function(cc) tabulate(ig$year_id[ig$cause_num == cc], nyy)
n_h <- count_cy(1); n_l <- count_cy(2); n_u <- count_cy(3)

obs <- tibble(tile = tiles) |>
  left_join(ig |> count(tile, name = "obs_all"), by = "tile") |>
  left_join(ig |> filter(cause_num == 1) |> count(tile, name = "obs_h"), by = "tile") |>
  left_join(ig |> filter(cause_num == 2) |> count(tile, name = "obs_l"), by = "tile") |>
  mutate(across(starts_with("obs"), ~ replace_na(.x, 0)))
# ignitions in tiles without any background cell (edge of the 500 m buffer)
lost <- sum(!ig$tile %in% tiles)

vfi_pop <- X_pop_fi[, "vfi", ]   # N x ny
tfi_pop <- X_pop_fi[, "tfi", 1]
dh <- X_pop_dist[, "dhz"]; dr <- X_pop_dist[, "drz"]

expected_tiles <- function(model) {
  path <- if (model == "v1") file.path("files", "ignition") else file.path("files", "ignition_v2")
  mod <- readRDS(file.path(path, "ignition_model_samples.rds"))
  pars <- c("c_vfi_h", "c_vfi_l", "c_tfi_h", "c_tfi_l", "c_dist_h", "c_dist_r", "human_prop")
  dd <- as.matrix(mod, pars)
  if (model == "v2") {
    gb <- readRDS(file.path(path, "ignition_gp_basis.rds"))
    B <- PredictMat(gb$sm, pop[, c("x", "y")]) / gb$scale
    bh <- as.matrix(mod, "beta_h"); bl <- as.matrix(mod, "beta_l")
    tfi_term <- function(b) plogis(b * (tfi_pop - gb$tfi_50), log.p = TRUE)
  } else {
    tfi_term <- function(b) b * tfi_pop
  }
  set.seed(1)
  draws <- sample(nrow(dd), ndraws)
  hp_mean <- mean(dd[, "human_prop"])
  # expected counts by tile and draw, for human, lightning, all
  E <- array(0, c(ntile, ndraws, 3), dimnames = list(NULL, NULL, c("h", "l", "all")))
  for (k in seq_along(draws)) {
    p <- dd[draws[k], ]
    st_h <- tfi_term(p["c_tfi_h"]) + p["c_dist_h"] * dh + p["c_dist_r"] * dr
    st_l <- tfi_term(p["c_tfi_l"])
    if (model == "v2") {
      st_h <- st_h + as.vector(B %*% bh[draws[k], ])
      st_l <- st_l + as.vector(B %*% bl[draws[k], ])
    }
    for (y in 1:nyy) {
      if (n_h[y] + n_l[y] + n_u[y] == 0) next
      eh <- p["c_vfi_h"] * vfi_pop[, y] + st_h; ph <- exp(eh - max(eh)); ph <- ph / sum(ph)
      el <- p["c_vfi_l"] * vfi_pop[, y] + st_l; pl <- exp(el - max(el)); pl <- pl / sum(pl)
      th <- as.vector(rowsum(ph, pop_tile, reorder = TRUE))
      tl <- as.vector(rowsum(pl, pop_tile, reorder = TRUE))
      E[, k, "h"] <- E[, k, "h"] + n_h[y] * th
      E[, k, "l"] <- E[, k, "l"] + n_l[y] * tl
      E[, k, "all"] <- E[, k, "all"] + (n_h[y] + hp_mean * n_u[y]) * th +
                                       (n_l[y] + (1 - hp_mean) * n_u[y]) * tl
    }
  }
  tibble(tile = tiles, model = model, n_bg = n_bg,
         exp_h = rowMeans(E[, , "h"]), exp_l = rowMeans(E[, , "l"]),
         exp_all = rowMeans(E[, , "all"]))
}

res <- map_dfr(models, expected_tiles) |> left_join(obs, by = "tile")
res <- res |>
  separate(tile, c("ix", "iy"), sep = "_", remove = FALSE, convert = TRUE) |>
  mutate(xc = x0 + (ix + 0.5) * tile_km * 1000, yc = y0 + (iy + 0.5) * tile_km * 1000)
write_csv(res, file.path(out_dir, sprintf("tile_check_%dkm.csv", tile_km)))

# summaries: Pearson chi-square over tiles with enough background, by cause
fit_summ <- res |>
  filter(n_bg >= 20) |>
  pivot_longer(c(exp_h, exp_l, exp_all), names_to = "cause", values_to = "expected",
               names_prefix = "exp_") |>
  mutate(observed = case_when(cause == "h" ~ obs_h, cause == "l" ~ obs_l, TRUE ~ obs_all)) |>
  group_by(model, cause) |>
  summarise(tiles = n(),
            pearson_chisq = sum((observed - expected)^2 / pmax(expected, 0.5)),
            observed = sum(observed), expected = sum(expected),
            .groups = "drop")
print(as.data.frame(fit_summ), digits = 3)
write_csv(fit_summ, file.path(out_dir, sprintf("tile_check_%dkm_summary.csv", tile_km)))
cat("ignitions outside any tile with background cells:", lost, "\n")

# maps ------------------------------------------------------------------------
pnnh_df <- as.data.frame(geom(pnnh))
cause_lab <- c(all = "all causes", h = "human (known)", l = "lightning (known)")
long <- res |>
  filter(n_bg >= 20) |>
  pivot_longer(c(exp_h, exp_l, exp_all), names_to = "cause", values_to = "expected",
               names_prefix = "exp_") |>
  mutate(observed = case_when(cause == "h" ~ obs_h, cause == "l" ~ obs_l, TRUE ~ obs_all),
         resid = (observed - expected) / sqrt(pmax(expected, 0.5)),
         cause = factor(cause_lab[cause], levels = cause_lab))

base_map <- function(d, fill_var, title, scale) {
  ggplot(d, aes(xc, yc)) +
    geom_tile(aes(fill = .data[[fill_var]]), width = tile_km * 1000, height = tile_km * 1000) +
    geom_path(data = pnnh_df, aes(x, y, group = interaction(part, hole)),
              inherit.aes = FALSE, linewidth = 0.2) +
    facet_grid(model ~ cause) + scale + coord_equal() + theme_void() +
    theme(strip.text = element_text(size = 9)) + labs(title = title)
}

p_res <- base_map(long, "resid",
  sprintf("Pearson residual per %d km tile: (observed - expected) / sqrt(expected)", tile_km),
  scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B",
                       limits = c(-4, 4), oob = scales::squish, name = "residual"))
ggsave(file.path(out_dir, sprintf("tile_check_%dkm_residuals.png", tile_km)), p_res,
       width = 22, height = 9 * length(models) + 3, units = "cm", dpi = 200, bg = "white")

p_counts <- long |>
  pivot_longer(c(observed, expected), names_to = "what", values_to = "n") |>
  mutate(model = paste(model, what)) |>
  filter(!(what == "observed" & model != paste(models[1], "observed"))) |>
  base_map("n", "Observed and expected ignitions per tile",
           scale_fill_viridis_c(trans = "sqrt", name = "ignitions"))
ggsave(file.path(out_dir, sprintf("tile_check_%dkm_counts.png", tile_km)), p_counts,
       width = 22, height = 9 * (length(models) + 1) + 3, units = "cm", dpi = 200, bg = "white")

cat("written to", out_dir, "\n")
