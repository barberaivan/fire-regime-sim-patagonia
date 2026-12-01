# Burn-probability maps of a regime run (IGNITION-CHANGE.md, step 9): annual burn probability
# per experiment, linear scale in %, 300 m means over burnable cells, park + 10 km buffer, on a
# shared colour scale (the display lesson of step 5b: log scales show every single fire).
# Optionally next to the thesis modern map and step 5b's condition C (v2, flat ring, legacy
# spread, shift -0.95).
#
#   REGIME_NAME         run folder under regime_runs/ (required)
#   REGIME_EXPERIMENTS  comma-separated, e.g. "2000_modern" (default: all present)
#   REGIME_COMPARE=1    add the thesis map and condition C (modern only makes sense)
#
# Reads: regime_runs/<name>/<experiment>/batch_XX.rds (whatever batches exist), the spread
#   landscape grid and veg layer, the park polygon and buffer
# Writes: regime_runs/<name>/maps/burn_prob_<experiment>.tif (30 m),
#   burn_prob_maps_linear.png (park + buffer, one row, capped at 4.5 %),
#   and, when the 9 experiments are there, burn_prob_park_9_top<cap>.png: park only, decade x
#   scenario grid (modern repeated in both rows as the reference), one shared linear scale per
#   figure. No single cap shows both modern and 2090 ssp585, hence two: 10 % and 1.5 %.
#   REGIME_REPLOT=1 redraws from the tifs without reading the batches.
# Runtime: ~1 min per 1000 seasons; ~3 GB RAM (safe next to a 3-core run).

library(tidyverse); theme_set(theme_bw())
library(terra)

run_name <- Sys.getenv("REGIME_NAME")
if(run_name == "") stop("set REGIME_NAME")
run_dir <- file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name)
exps <- Sys.getenv("REGIME_EXPERIMENTS")
exps <- if(exps == "") list.dirs(run_dir, recursive = FALSE, full.names = FALSE) else
  strsplit(exps, ",")[[1]]
exps <- setdiff(exps, "maps")
compare <- Sys.getenv("REGIME_COMPARE") == "1"
out_dir <- file.path(run_dir, "maps")
dir.create(out_dir, showWarnings = FALSE)
replot <- Sys.getenv("REGIME_REPLOT") == "1"

land_rast <- rast(file.path("data", "pnnh_images", "pnnh_data_spread_buffered_30m.tif"))[[1]]
veg <- readRDS(file.path("data", "pnnh_images",
                         "pnnh_spread_landscape_urban-nonburnable.rds"))[, , "veg"]
stopifnot(all(dim(veg) == dim(land_rast)[1:2]))
burnable <- as.vector(t(veg)) != 99     # terra cells run by row
rm(veg); invisible(gc())
pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- project(pnnh[pnnh$nombre == "Nahuel Huapi", ], "EPSG:5343")
pnnh_buff <- vect(file.path("data", "protected_areas", "pnnh_buff_10000.shp"))
in_park <- !is.na(values(rasterize(pnnh, land_rast), mat = FALSE))
nc <- ncell(land_rast); ncol_l <- ncol(land_rast)

maps <- list(); labs <- character()
for(e in exps) {
  files <- list.files(file.path(run_dir, e), pattern = "^batch_\\d+\\.rds$", full.names = TRUE)
  if(length(files) == 0) next
  tif <- file.path(out_dir, paste0("burn_prob_", e, ".tif"))
  if(replot && file.exists(tif)) {
    maps[[e]] <- rast(tif); names(maps[[e]]) <- e
    labs[e] <- sprintf("%s\npark mean %.5f", e,
                       mean(values(maps[[e]], mat = FALSE)[in_park & burnable]))
    next
  }
  message("reading ", e, " (", length(files), " batches)")
  acc <- numeric(nc); ns <- 0
  for(f in files) {
    sims <- readRDS(f)
    cells <- unlist(lapply(sims, function(s) lapply(s$burned_ids_list, function(b)
      (b[1, ] - 1) * ncol_l + b[2, ])))
    acc <- acc + tabulate(cells, nbins = nc)
    ns <- ns + length(sims)
    rm(sims, cells); invisible(gc())
  }
  bp <- acc / ns
  bp[!burnable] <- NA
  r <- setValues(land_rast, bp); names(r) <- e
  writeRaster(r, file.path(out_dir, paste0("burn_prob_", e, ".tif")), overwrite = TRUE,
              datatype = "FLT4S")
  maps[[e]] <- r
  labs[e] <- sprintf("%s, %d seasons\npark mean %.5f", e, ns,
                     mean(bp[in_park & burnable]))
  message(labs[e])
}
if(compare) {
  th <- rast(file.path("files", "fire_regime_simulation", "burn_prob_map-modern.tif"))
  th <- setValues(th, ifelse(burnable, values(th, mat = FALSE), NA)); names(th) <- "thesis"
  cc <- rast(file.path("files", "fire_regime_simulation_v2", "ring_experiment", "burn_prob_C.tif"))
  names(cc) <- "C"
  maps <- c(list(thesis = th, C = cc), maps)
  labs <- c(thesis = sprintf("Thesis map, 2000 seasons\npark mean %.5f",
                             mean(values(th, mat = FALSE)[in_park & burnable], na.rm = TRUE)),
            C = sprintf("Step 5b C (legacy spread, -0.95), 1000\npark mean %.5f",
                        mean(values(cc, mat = FALSE)[in_park & burnable], na.rm = TRUE)),
            labs)
}

all_r <- rast(maps)
r300 <- aggregate(all_r, 10, mean, na.rm = TRUE) |> mask(pnnh_buff)
d <- as.data.frame(r300 * 100, xy = TRUE) |>
  pivot_longer(-c(x, y), names_to = "m", values_to = "bp") |>
  mutate(m = factor(labs[m], levels = labs[names(maps)]))
top <- 4.5   # % cap, as the step 5b thesis-style maps
outline <- function(v) geom_path(data = as.data.frame(geom(v)),
                                 aes(x, y, group = interaction(part, hole)),
                                 inherit.aes = FALSE, linewidth = 0.2)
p <- ggplot(d, aes(x, y, fill = pmin(bp, top))) + geom_raster() +
  outline(pnnh) + outline(pnnh_buff) +
  facet_wrap(~ m, nrow = 1) +
  scale_fill_viridis_c(option = "F", direction = -1, limits = c(0, top),
                       name = "annual burn probability (%, 300 m mean)") +
  coord_equal() + theme_void() +
  theme(legend.position = "bottom", legend.key.width = unit(1.5, "cm")) +
  labs(title = paste("Regime run", run_name, ": linear scale, park and buffer"))
ggsave(file.path(out_dir, "burn_prob_maps_linear.png"), p, width = 8 * length(maps),
       height = 17, units = "cm", dpi = 200, bg = "white")

# park only, the 9 experiments on one scale
scens <- c("ssp126", "ssp245", "ssp370", "ssp585")
nine <- c("2000_modern", paste0(rep(c("2040_", "2090_"), each = 4), scens))
if(all(nine %in% names(maps))) {
  park300 <- crop(r300[[nine]], pnnh) |> mask(pnnh)
  dp <- as.data.frame(park300 * 100, xy = TRUE) |>
    pivot_longer(-c(x, y), names_to = "m", values_to = "bp") |>
    separate(m, c("dec", "scen"), sep = "_")
  dp <- bind_rows(filter(dp, scen != "modern"),
                  filter(dp, scen == "modern") |> mutate(dec = "2040"),
                  filter(dp, scen == "modern") |> mutate(dec = "2090")) |>
    mutate(dec = paste0(dec, "s"), scen = factor(scen, c("modern", scens)))
  pm <- sapply(nine, function(e) mean(values(maps[[e]], mat = FALSE)[in_park & burnable]) * 100)
  lab <- tibble(m = nine, v = pm) |> separate(m, c("dec", "scen"), sep = "_")
  lab <- bind_rows(filter(lab, scen != "modern"),
                   filter(lab, scen == "modern") |> mutate(dec = "2040"),
                   filter(lab, scen == "modern") |> mutate(dec = "2090")) |>
    mutate(dec = paste0(dec, "s"), scen = factor(scen, c("modern", scens)),
           lab = sprintf("%.2f %%", v))
  for(tp in c(10, 1.5)) {
    p9 <- ggplot(dp, aes(x, y)) + geom_raster(aes(fill = pmin(bp, tp))) +
      outline(pnnh) +
      geom_text(data = lab, aes(label = lab), x = Inf, y = Inf, hjust = 1.1, vjust = 1.5, size = 3) +
      facet_grid(dec ~ scen) +
      scale_fill_viridis_c(option = "F", direction = -1, limits = c(0, tp),
                           name = sprintf("annual burn probability (%%, 300 m mean, capped at %g)", tp)) +
      coord_equal() + theme_void() +
      theme(legend.position = "bottom", legend.key.width = unit(1.5, "cm"),
            plot.margin = margin(5, 5, 5, 5))
    ggsave(file.path(out_dir, sprintf("burn_prob_park_9_top%g.png", tp)), p9, width = 34,
           height = 22, units = "cm", dpi = 200, bg = "white")
  }
}
message("written to ", out_dir)
