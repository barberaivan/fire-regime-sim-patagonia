# Ring experiment maps (IGNITION-CHANGE.md, step 5b): annual burn probability in the
# park, 1999-2022, for each condition, on a shared colour scale, plus a summary table.
#
#   A        v1, modelled ring, thesis cell pool  thesis batches 01..10 (1000 seasons)
#   A_fixed  v1, modelled ring, fixed cell pool   (only if that run exists)
#   B        v1, flat ring                        ring_experiment/v1_flat
#   C        v2, flat ring                        ring_experiment/v2_flat
#
# Reads: the batch files above, the spread landscape, the park polygon (no simulate.R)
# Writes: files/fire_regime_simulation_v2/ring_experiment/
#   burn_prob_<cond>.tif (30 m), burn_prob_maps.png, burn_prob_log_ratios.png,
#   ring_experiment_summary.csv
# Runtime: a few minutes (mostly reading the batches).

library(tidyverse); theme_set(theme_bw())
library(terra)
library(patchwork)

out_dir <- file.path("files", "fire_regime_simulation_v2", "ring_experiment")

conds <- list(
  A = list(lab = "A: v1, modelled ring (thesis)",
           files = file.path("files", "fire_regime_simulation",
                             sprintf("frs_2000_modern_batch_%02d.rds", 1:10))),
  A_fixed = list(lab = "A fixed: v1, modelled ring, fixed cell pool",
                 files = file.path(out_dir, "v1_model", sprintf("batch_%02d.rds", 1:10))),
  B = list(lab = "B: v1, flat ring",
           files = file.path(out_dir, "v1_flat", sprintf("batch_%02d.rds", 1:10))),
  C = list(lab = "C: v2, flat ring",
           files = file.path(out_dir, "v2_flat", sprintf("batch_%02d.rds", 1:10)))
)
avail <- sapply(conds, function(x) all(file.exists(x$files)))
if(!all(avail[c("A", "B", "C")]))
  warning("incomplete conditions (missing batch files): ",
          paste(names(avail)[!avail], collapse = ", "))
conds <- conds[avail]

# landscape grid of the burned ids, park mask, burnable cells
land_rast <- rast(file.path("data", "pnnh_images", "pnnh_data_spread_buffered_30m.tif"))[[1]]
veg <- readRDS(file.path("data", "pnnh_images",
                         "pnnh_spread_landscape_urban-nonburnable.rds"))[, , "veg"]
stopifnot(all(dim(veg) == dim(land_rast)[1:2]))
burnable <- as.vector(t(veg)) != 99     # terra cells run by row
rm(veg); gc()
pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- pnnh[pnnh$nombre == "Nahuel Huapi", ]
pnnh <- project(pnnh, "EPSG:5343")
in_park <- !is.na(values(rasterize(pnnh, land_rast), mat = FALSE))
nc <- ncell(land_rast); ncol_l <- ncol(land_rast)
park_burnable <- in_park & burnable

summ <- list(); bp_r <- list(); half_r <- list()
for(cn in names(conds)) {
  message("reading ", cn)
  acc <- numeric(nc)
  acc_h <- list(numeric(nc), numeric(nc)); ns_h <- c(0, 0)   # batches 1-5 and 6-10
  ns <- 0; nf <- 0; ig <- c(0, 0); igr <- c(0, 0); has_ring <- TRUE
  park_burn_total <- 0; park_burn_from_ring <- 0
  for(fi in seq_along(conds[[cn]]$files)) {
    f <- conds[[cn]]$files[fi]
    h <- if(fi <= 5) 1 else 2
    sims <- readRDS(f)
    ns_h[h] <- ns_h[h] + length(sims)
    batch_cells <- vector("list", length(sims) * 20); nbc <- 0
    for(s in sims) {
      ns <- ns + 1
      ig <- ig + s$ig_count
      if(is.null(s$ig_count_ring)) has_ring <- FALSE else igr <- igr + s$ig_count_ring
      nfs <- length(s$burned_ids_list)
      if(nfs == 0) next
      nf <- nf + nfs
      for(k in seq_len(nfs)) {
        b <- s$burned_ids_list[[k]]
        cells <- (b[1, ] - 1) * ncol_l + b[2, ]
        nbc <- nbc + 1; batch_cells[[nbc]] <- cells
        inp <- sum(in_park[cells])
        park_burn_total <- park_burn_total + inp
        if(!s$size_fwi_table$inside_park[k]) park_burn_from_ring <- park_burn_from_ring + inp
      }
    }
    tb <- tabulate(unlist(batch_cells[seq_len(nbc)]), nbins = nc)   # once per batch
    acc <- acc + tb
    acc_h[[h]] <- acc_h[[h]] + tb
    rm(sims, batch_cells); gc()
  }
  bp <- acc / ns
  bp[!burnable] <- NA
  r <- setValues(land_rast, bp); names(r) <- cn
  writeRaster(r, file.path(out_dir, paste0("burn_prob_", cn, ".tif")), overwrite = TRUE,
              datatype = "FLT4S")
  bp_r[[cn]] <- r
  for(h in 1:2) {
    bh <- acc_h[[h]] / ns_h[h]; bh[!burnable] <- NA
    half_r[[paste0(cn, "_h", h)]] <- setValues(land_rast, bh)
  }
  summ[[cn]] <- tibble(
    condition = conds[[cn]]$lab, seasons = ns,
    bp_park = mean(bp[park_burnable]),
    ig_human_per_season = ig[1] / ns, ig_lightning_per_season = ig[2] / ns,
    ring_share_ig_human = if(has_ring) igr[1] / ig[1] else NA,
    ring_share_ig_lightning = if(has_ring) igr[2] / ig[2] else NA,
    fires_per_season = nf / ns,
    park_burned_from_ring_fires = park_burn_from_ring / park_burn_total)
}
summ <- bind_rows(summ)
write_csv(summ, file.path(out_dir, "ring_experiment_summary.csv"))
cat("\nobserved park burn probability 1999-2022: 0.00099\n")
print(as.data.frame(summ), digits = 3)

# maps: 300 m means over burnable cells, park only, shared log scale ----------------
bp_all <- rast(bp_r)
bp300 <- aggregate(bp_all, 10, mean, na.rm = TRUE) |> mask(pnnh)
labs_c <- setNames(sapply(conds, `[[`, "lab"), names(conds))
d300 <- as.data.frame(bp300, xy = TRUE) |>
  pivot_longer(-c(x, y), names_to = "cond", values_to = "bp") |>
  mutate(cond = factor(labs_c[cond], levels = labs_c))
lims <- c(1e-5, quantile(d300$bp, 0.999, na.rm = TRUE))
pnnh_df <- as.data.frame(geom(pnnh))
outline <- geom_path(data = pnnh_df, aes(x, y, group = interaction(part, hole)),
                     inherit.aes = FALSE, linewidth = 0.2)
map_theme <- list(coord_equal(), theme_void(),
                  theme(legend.position = "bottom", legend.key.width = unit(1.5, "cm")))
p_map <- ggplot(d300, aes(x, y, fill = pmin(pmax(bp, lims[1]), lims[2]))) +
  geom_raster() + outline + facet_wrap(~ cond, nrow = 1) +
  scale_fill_viridis_c(option = "inferno", trans = "log10", limits = lims,
                       name = "annual burn probability (300 m mean)") +
  map_theme + labs(title = "Burn probability in the park, 1999-2022, 1000 seasons per condition")
ggsave(file.path(out_dir, "burn_prob_maps.png"), p_map, width = 9 * length(conds),
       height = 16, units = "cm", dpi = 200, bg = "white")

# log2 ratios at 2 km, against A ------------------------------------------------------
bp2k <- aggregate(bp_all, 67, mean, na.rm = TRUE) |> mask(pnnh)
others <- setdiff(names(conds), "A")
rat <- lapply(others, function(cn) {
  r <- log2(bp2k[[cn]] / bp2k[["A"]]); names(r) <- paste(cn, "vs A"); r
})
if("B" %in% names(conds) && "C" %in% names(conds)) {
  r <- log2(bp2k[["C"]] / bp2k[["B"]]); names(r) <- "C vs B"; rat <- c(rat, list(r))
}
# noise reference: the same condition, batches 1-5 against 6-10 (500 seasons each, so
# noisier than a 1000 vs 1000 comparison by about sqrt(2))
halves <- rast(half_r); names(halves) <- names(half_r)
h2k <- aggregate(halves, 67, mean, na.rm = TRUE) |> mask(pnnh)
r <- log2(h2k[["B_h2"]] / h2k[["B_h1"]]); names(r) <- "noise: B, half 2 vs half 1"
rat <- c(rat, list(r))
# agreement between maps at 2 km: correlation of log10 burn probability over cells
# burned in both (conditions and half-conditions)
lc <- function(a, b) { ok <- is.finite(a) & is.finite(b) & a > 0 & b > 0
  cor(log10(a[ok]), log10(b[ok])) }
v2 <- values(bp2k); vh <- values(h2k)
pairs_c <- combn(colnames(v2), 2)
agree <- bind_rows(
  tibble(comparison = paste(pairs_c[1, ], "vs", pairs_c[2, ]),
         cor_log_2km = apply(pairs_c, 2, function(p) lc(v2[, p[1]], v2[, p[2]]))),
  tibble(comparison = paste0("noise ", names(conds), ": half 1 vs half 2"),
         cor_log_2km = sapply(names(conds), function(cn)
           lc(vh[, paste0(cn, "_h1")], vh[, paste0(cn, "_h2")]))))
write_csv(agree, file.path(out_dir, "ring_experiment_agreement_2km.csv"))
cat("\nagreement between maps (2 km, log10 burn probability):\n"); print(as.data.frame(agree), digits = 2)
drat <- as.data.frame(rast(rat), xy = TRUE) |>
  pivot_longer(-c(x, y), names_to = "cmp", values_to = "lr") |>
  mutate(cmp = factor(cmp, levels = sapply(rat, names)))
p_rat <- ggplot(drat, aes(x, y, fill = pmin(pmax(lr, -3), 3))) +
  geom_tile(width = 2010, height = 2010) + outline + facet_wrap(~ cmp, nrow = 1) +
  scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B", limits = c(-3, 3),
                       name = "log2 burn-probability ratio (2 km means)") +
  map_theme + labs(title = "Where the conditions differ")
ggsave(file.path(out_dir, "burn_prob_log_ratios.png"), p_rat, width = 9 * length(rat),
       height = 16, units = "cm", dpi = 200, bg = "white")
message("written to ", out_dir)

# thesis-style maps: linear scale in %, park + buffer, as in the thesis figures ---------
# (a single fire in 1000 seasons is 0.1 %, close to the background colour on this scale)
thesis_map <- rast(file.path("files", "fire_regime_simulation", "burn_prob_map-modern.tif"))
names(thesis_map) <- "thesis"
stopifnot(compareGeom(thesis_map, land_rast))
thesis_map <- setValues(thesis_map, ifelse(burnable, values(thesis_map, mat = FALSE), NA))
pnnh_buff <- vect(file.path("data", "protected_areas", "pnnh_buff_10000.shp"))
lin <- c(thesis_map, bp_all)
lin300 <- aggregate(lin, 10, mean, na.rm = TRUE) |> mask(pnnh_buff)
labs_l <- c(thesis = "Thesis map (2000 seasons)", labs_c)
dl <- as.data.frame(lin300 * 100, xy = TRUE) |>
  pivot_longer(-c(x, y), names_to = "cond", values_to = "bp") |>
  mutate(cond = factor(labs_l[cond], levels = labs_l))
buff_df <- as.data.frame(geom(pnnh_buff))
p_lin <- ggplot(dl, aes(x, y, fill = pmin(bp, 4.5))) + geom_raster() + outline +
  geom_path(data = buff_df, aes(x, y, group = interaction(part, hole)),
            inherit.aes = FALSE, linewidth = 0.2) +
  facet_wrap(~ cond, nrow = 1) +
  scale_fill_viridis_c(option = "F", direction = -1, limits = c(0, 4.5),
                       name = "annual burn probability (%, 300 m mean)") +
  map_theme + labs(title = "Thesis-style display: linear scale, park and buffer")
ggsave(file.path(out_dir, "burn_prob_maps_linear.png"), p_lin, width = 8 * nlyr(lin300),
       height = 16, units = "cm", dpi = 200, bg = "white")
cat("\nthesis map vs condition A (same runs, first 1000 seasons), 2 km log cor: ",
    round(lc(values(aggregate(thesis_map, 67, mean, na.rm = TRUE) |> mask(pnnh)),
             v2[, "A"]), 2), "\n")
