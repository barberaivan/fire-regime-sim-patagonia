# The thesis projection figures (chapter 4) for the v2 workshop run, in Spanish, same design.
# v1's plots.R is left untouched, so the thesis version stays reproducible.
#
# Reads: files/fire_regime_simulation_v2/regime_runs/<run>/{<exp>/batch_XX.rds,
#   maps/burn_prob_<exp>.tif (regime_maps.R)}, data/pnnh_images/pnnh_ignition_prob_120m_v2.tif
#   (ignition_probability_map_v2.R), files/fire_regime_simulation/spread_prob_map_120m.tif
#   (spread_probability_map.R: SMC static spread, posterior-mean escape), and the thesis
#   burned-proportion table, only for a printed check of the estimator.
# Writes: regime_runs/<run>/season_burned_lightning.csv (one row per season; delete to recompute)
#   and regime_runs/<run>/figures_es/: burn_prob_models_modern, burn_prob_2040, burn_prob_2090,
#   burn_prob_mean_comparison, burn_prob_light_mean_comparison, burn_prob_cdf (png and pdf),
#   burn_prob_means.{csv,tex}, burn_prob_quantiles.csv, burn_prob_reference_lines.csv
#   and the 16:9 slide figures (*_16x9)
# Runtime: ~5 min the first time (reads the 180 batches), ~2 min after.
#
# Differences with the thesis figures:
#  - means over seasons with 95 % bootstrap intervals, instead of beta-binomial models (brms); the
#    lightning share is the mean over seasons with burned area in the park of the season's share
#  - maps drawn from 150 m means (the thesis decimated a 30 m raster), colour scale capped at the
#    99.9 % quantile; ignition panels inside the park only, capped at their 99 % (human) and 99.9 % (lightning)
#    quantile: human mass is concentrated in few cells
#  - escape is the posterior mean (the thesis panel was a single draw by mistake), spread is SMC

library(tidyverse)
library(terra)
library(tidyterra)
library(ggspatial)
library(viridis)
library(patchwork)

run_name <- Sys.getenv("REGIME_NAME", "workshop_shift-1.05")
run_dir <- file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name)
out_dir <- file.path(run_dir, "figures_es")
dir.create(out_dir, showWarnings = FALSE)
save_fig <- function(p, name, w, h) {
  ggsave(file.path(out_dir, paste0(name, ".png")), p, width = w, height = h, units = "cm",
         dpi = 400, bg = "white")
  ggsave(file.path(out_dir, paste0(name, ".pdf")), p, width = w, height = h, units = "cm",
         device = cairo_pdf)
}

scens <- c("ssp126", "ssp245", "ssp370", "ssp585")
sc_names <- c("SSP1-2.6", "SSP2-4.5", "SSP3-7.0", "SSP5-8.5")
exps <- tibble(exp = c("2000_modern", paste0(rep(c("2040_", "2090_"), each = 4), scens)),
               period = factor(c("1999-2022", rep(c("2040-2049", "2090-2099"), each = 4))),
               scenario = factor(c("Moderno", sc_names, sc_names), levels = c("Moderno", sc_names)))

# themes of plots.R
nice_theme <- function() theme_classic() + theme(
  panel.border = element_blank(), panel.grid = element_blank(),
  axis.line = element_line(linewidth = 0.3), axis.text = element_text(size = 9),
  axis.title = element_text(size = 11), plot.title = element_text(size = 11),
  strip.text = element_text(size = 11),
  strip.background = element_rect(fill = "white", color = "white"),
  panel.grid.major.y = element_line(linewidth = 0.25, color = "gray80"))
map_theme <- function() theme_minimal() + theme(
  panel.border = element_blank(), panel.grid = element_blank(), axis.line = element_blank(),
  axis.text = element_text(size = 7), axis.title = element_blank(),
  plot.title = element_text(size = 9), legend.title = element_text(size = 9),
  legend.text = element_text(size = 8), strip.text = element_text(size = 9),
  strip.background = element_rect(fill = "white", color = "white"),
  axis.ticks = element_line(linewidth = 0.1, color = "gray20"), legend.key.width = unit(2, "mm"))

land_rast <- rast(file.path("data", "pnnh_images", "pnnh_data_spread_buffered_30m.tif"))[[1]]
veg <- readRDS(file.path("data", "pnnh_images",
                         "pnnh_spread_landscape_urban-nonburnable.rds"))[, , "veg"]
burnable <- as.vector(t(veg)) != 99     # terra cells run by row
rm(veg); invisible(gc())
pnnh <- project(vect(file.path("data", "protected_areas", "apn_limites.shp")) |>
                  (\(x) x[x$nombre == "Nahuel Huapi", ])(), "EPSG:5343")
pnnh_buff <- project(vect(file.path("data", "protected_areas", "pnnh_buff_10000.shp")), "EPSG:5343")
in_park <- !is.na(values(rasterize(pnnh, land_rast), mat = FALSE))
n_park <- sum(in_park & burnable)
ncol_l <- ncol(land_rast)

# Burned cells and lightning-burned cells in the park, by season -----------

sfile <- file.path(run_dir, "season_burned_lightning.csv")
if(file.exists(sfile)) { seas <- read_csv(sfile, show_col_types = FALSE) } else {
  seas <- map_dfr(exps$exp, function(e) {
    message("reading ", e)
    map_dfr(list.files(file.path(run_dir, e), "^batch_\\d+\\.rds$", full.names = TRUE), function(f)
      map_dfr(readRDS(f), function(s) {
        bl <- s$burned_ids_list
        if(length(bl) == 0) return(tibble(exp = e, burned = 0, light = 0))
        # the size table must list the fires in the order of the burned-cell list
        stopifnot(s$size_fwi_table$size == sapply(bl, ncol))
        n <- vapply(bl, function(b) sum(in_park[(b[1, ] - 1) * ncol_l + b[2, ]]), numeric(1))
        tibble(exp = e, burned = sum(n), light = sum(n[s$size_fwi_table$cause == "lightning"]))
      }))
  })
  write_csv(seas, sfile)
}
stopifnot(all(table(seas$exp) == 2000))
seas <- seas |> mutate(perc = burned / n_park * 100, lperc = light / burned * 100) |>
  left_join(exps, by = "exp")

set.seed(1)
B <- 4000
boot <- function(x) replicate(B, mean(sample(x, replace = TRUE)))
bq <- lapply(split(seas$perc, seas$exp), boot)
bl <- lapply(split(seas$lperc[seas$burned > 0], seas$exp[seas$burned > 0]), boot)
ci <- function(x) quantile(x, c(0.025, 0.975), names = FALSE)
summ <- exps |> mutate(
  mean = map_dbl(exp, ~ mean(seas$perc[seas$exp == .x])),
  lower = map_dbl(exp, ~ ci(bq[[.x]])[1]), upper = map_dbl(exp, ~ ci(bq[[.x]])[2]),
  fac = mean / mean[1],
  fac_l = map_dbl(exp, ~ ci(bq[[.x]] / bq[["2000_modern"]])[1]),
  fac_u = map_dbl(exp, ~ ci(bq[[.x]] / bq[["2000_modern"]])[2]),
  lmean = map_dbl(exp, ~ mean(seas$lperc[seas$exp == .x & seas$burned > 0])),
  llower = map_dbl(exp, ~ ci(bl[[.x]])[1]), lupper = map_dbl(exp, ~ ci(bl[[.x]])[2]),
  lfac = lmean / lmean[1],
  lfac_l = map_dbl(exp, ~ ci(bl[[.x]] / bl[["2000_modern"]])[1]),
  lfac_u = map_dbl(exp, ~ ci(bl[[.x]] / bl[["2000_modern"]])[2]),
  n_burned = map_int(exp, ~ sum(seas$burned[seas$exp == .x] > 0)),
  larea = map_dbl(exp, ~ 100 * sum(seas$light[seas$exp == .x]) / sum(seas$burned[seas$exp == .x])))
write_csv(summ, file.path(out_dir, "burn_prob_means.csv"))
print(as.data.frame(summ), digits = 3)

# check of the lightning estimator on the thesis seasons (thesis models: 25.3 % modern, 34.2 %
# 2090 SSP5-8.5)
th <- readRDS(file.path("files", "fire_regime_simulation", "burn_prop_distribution_merged.rds"))
cat("thesis seasons, mean lightning share with the estimator used here:\n")
print(with(th[th$burned_count > 0, ], round(tapply(light_count / burned_count, experiment, mean) * 100, 1)))

f2 <- function(m, l, u) ifelse(l == u, sprintf("%.2f", m), sprintf("%.2f [%.2f; %.2f]", m, l, u))
tabl <- with(summ, data.frame(Período = period, Escenario = scenario,
  q = f2(mean, lower, upper), fq = c("1", f2(fac, fac_l, fac_u)[-1]),
  r = f2(lmean, llower, lupper), fr = c("1", f2(lfac, lfac_l, lfac_u)[-1])))
names(tabl)[3:6] <- c("Proporción quemada anual (\\%)", "Factor de cambio",
                      "Fracción quemada por rayos (\\%)", "Factor de cambio")
writeLines(knitr::kable(tabl, format = "latex", booktabs = TRUE, escape = FALSE),
           file.path(out_dir, "burn_prob_means.tex"))

# Bars --------------------------------------------------------------------

ww <- 0.9
# factor of change against the modern run, Spanish decimal comma, above each future error bar
fac_lab <- function(f) ifelse(f < 10, paste0("\u00d7", formatC(f, format = "f", digits = 1, decimal.mark = ",")),
                              paste0("\u00d7", round(f)))
bars <- function(d, ylab, tag, fac = FALSE, fac_size = 2.6, fac_bg = FALSE) ggplot(d, aes(period, m, ymin = lo, ymax = hi, color = scenario,
                                             fill = scenario)) +
  geom_bar(stat = "identity", position = position_dodge2(width = ww, preserve = "single"),
           linewidth = 0.3, alpha = 0.6, width = ww) +
  geom_linerange(position = position_dodge2(width = ww, preserve = "single"), show.legend = FALSE) +
  (if(fac && !fac_bg) geom_text(data = filter(d, scenario != "Moderno"),
                     aes(x = period, y = hi, label = fac_lab(f), group = scenario), inherit.aes = FALSE,
                     position = position_dodge(width = ww), vjust = -0.5, size = fac_size,
                     color = "gray20", show.legend = FALSE)) +
  (if(fac && fac_bg) geom_label(data = filter(d, scenario != "Moderno"),
                     aes(x = period, y = hi, label = fac_lab(f), group = scenario), inherit.aes = FALSE,
                     position = position_dodge(width = ww), vjust = -0.25, size = fac_size,
                     color = "gray20", fill = "white", border.colour = NA, linewidth = 0,
                     label.padding = unit(1.5, "pt"), show.legend = FALSE)) +
  scale_color_viridis(option = "C", discrete = TRUE, end = 0.8, name = "Escenario\nclimático") +
  scale_fill_viridis(option = "C", discrete = TRUE, end = 0.8, name = "Escenario\nclimático",
                     alpha = 0.5) +
  scale_y_continuous(expand = expansion(c(0, 0.05))) +
  labs(x = "Período", y = ylab, tag = tag) + nice_theme() +
  theme(plot.tag.position = c(0.19, 0.95))
p1 <- bars(transmute(summ, period, scenario, m = mean, lo = lower, hi = upper),
           "Proporción quemada\nanual (%)", "A")
p1f <- bars(transmute(summ, period, scenario, m = mean, lo = lower, hi = upper, f = fac),
            "Proporción quemada\nanual (%)", NULL, fac = TRUE) +
  scale_y_continuous(expand = expansion(c(0, 0.1)))
p2 <- bars(transmute(summ, period, scenario, m = lmean, lo = llower, hi = lupper),
           "Proporción quemada\npor rayos (%)", "B")
save_fig(p1f, "burn_prob_mean_comparison", 14, 8)
save_fig((p1 + theme(axis.text.x = element_blank(), axis.title.x = element_blank()) + p2) +
           plot_layout(nrow = 2, guides = "collect"), "burn_prob_light_mean_comparison", 14, 13)

# Slides, 16:9 (MapBiomas Fuego workshop) ---------------------------------
# Same bars with factors, sized for a 16:9 slide (25.4 x 14.29 cm: text sizes in pt are the sizes on
# a standard slide), and a variant with the annual burned proportion reported for other regions
# (the thesis defence slides 136 to 141, now from the sources). Ranges are drawn as two lines joined
# by a bracket, labels outside the panel, on the right.

refs <- tribble(
  ~label, ~lo, ~hi, ~periodo, ~fuente, ~nota,
  "Cerrado", 3.38, NA, "1985-2020",
  "Alencar et al. 2022, Remote Sens. 14:2510, Tabla 1 (MapBiomas Fogo)",
  "67068 / 1983017 km2 (\u00e1rea quemada anual media / \u00e1rea del bioma)",
  "C\u00f3rdoba", 1.3, 3.2, NA,
  "Arga\u00f1araz et al. 2020, Ecol. Austral (sierras del centro de la Argentina)",
  "rango citado en la tesis, cap. 3",
  "Chaco seco", 2.65, NA, "2001-2023",
  "Ferro et al. 2026, Int. J. Wildland Fire 35:WF25126",
  "media citada en la tesis (cap. 3) de la versi\u00f3n en revisi\u00f3n; el texto publicado da solo el rango interanual, 1.2 a 4.2 %: a confirmar",
  "Patagonia,\nprincipios del s. XX", 0.92, 1.48, "1890-1914",
  "Veblen et al. 2008, Int. J. Wildland Fire (en base a Willis 1914 y Rothkugel 1916)",
  "0.92: PN Nahuel Huapi (Willis 1914); 1.48: bosques de Neuqu\u00e9n, R\u00edo Negro y Chubut (Rothkugel 1916)",
  "Comarca andina", 1 / 1.29, NA, "1999-2022",
  "Barber\u00e1 et al. 2025, Fire Ecology (regi\u00f3n Centro-Sur)",
  "per\u00edodo de rotaci\u00f3n de 129 a\u00f1os: 1 / 129",
  "Bosque atl\u00e1ntico", 0.28, NA, "1985-2020",
  "Alencar et al. 2022, Remote Sens. 14:2510, Tabla 1 (MapBiomas Fogo)",
  "3122 / 1107419 km2 (\u00e1rea quemada anual media / \u00e1rea del bioma)") |>
  mutate(y = ifelse(is.na(hi), lo, (lo + hi) / 2))
refs |> transmute(region = gsub("\n", " ", label), valor = ifelse(is.na(hi), round(lo, 2), NA),
                  minimo = ifelse(is.na(hi), NA, lo), maximo = hi, periodo, fuente, nota) |>
  write_csv(file.path(out_dir, "burn_prob_reference_lines.csv"), na = "")

slide_theme <- theme(axis.text = element_text(size = 14), axis.title = element_text(size = 17),
                     legend.text = element_text(size = 14), legend.title = element_text(size = 15),
                     legend.key.size = unit(7, "mm"), axis.line = element_line(linewidth = 0.4))
p_slide <- bars(transmute(summ, period, scenario, m = mean, lo = lower, hi = upper, f = fac),
                "Proporci\u00f3n quemada anual (%)", NULL, fac = TRUE, fac_size = 4.6) +
  scale_y_continuous(expand = expansion(c(0, 0.08))) + slide_theme
save_fig(p_slide, "burn_prob_mean_comparison_16x9", 25.4, 14.29)

ref_lines <- refs |> select(label, lo, hi) |> pivot_longer(c(lo, hi), values_to = "yy") |>
  filter(!is.na(yy))
xr <- 3.6    # right edge of the panel
xl <- 0.47   # left bracket (C\u00f3rdoba overlaps Patagonia, so it goes inside the panel, on the left)
ref_col <- "gray15"
left <- refs$label == "C\u00f3rdoba"
p_refs <- bars(transmute(summ, period, scenario, m = mean, lo = lower, hi = upper, f = fac),
               "Proporci\u00f3n quemada anual (%)", NULL, fac = TRUE, fac_size = 4.6, fac_bg = TRUE)
p_refs$layers <- c(geom_hline(data = ref_lines, aes(yintercept = yy), linetype = "dashed",
                              linewidth = 0.55, color = ref_col),
                   p_refs$layers)
p_refs <- p_refs +
  # right: lines continue past the panel, ranges joined by a bracket
  geom_segment(data = filter(ref_lines, label != "C\u00f3rdoba"),
               aes(x = xr, xend = xr + 0.04, y = yy, yend = yy),
               inherit.aes = FALSE, color = ref_col, linewidth = 0.55) +
  geom_segment(data = filter(refs, !is.na(hi), !left), aes(x = xr + 0.04, xend = xr + 0.04, y = lo, yend = hi),
               inherit.aes = FALSE, color = ref_col, linewidth = 0.55) +
  geom_text(data = refs[!left, ], aes(x = xr + 0.09, y = y, label = label), inherit.aes = FALSE,
            hjust = 0, size = 4.6, lineheight = 0.85, color = ref_col) +
  # left: C\u00f3rdoba
  geom_segment(data = refs[left, ], aes(x = xl, xend = xl, y = lo, yend = hi),
               inherit.aes = FALSE, color = ref_col, linewidth = 0.55) +
  geom_label(data = refs[left, ], aes(x = xl + 0.04, y = y, label = label), inherit.aes = FALSE,
             hjust = 0, size = 4.6, color = ref_col, fill = "white", border.colour = NA, linewidth = 0) +
  coord_cartesian(xlim = c(0.4, xr), expand = FALSE, clip = "off") +
  scale_y_continuous(limits = c(0, 5.1), breaks = 0:5, expand = expansion(c(0, 0))) +
  slide_theme + theme(plot.margin = margin(10, 10, 5, 5),
                      legend.box.margin = margin(0, 0, 0, 105))
save_fig(p_refs, "burn_prob_mean_comparison_refs_16x9", 25.4, 14.29)

# Cumulative distribution -------------------------------------------------

cdf <- seas |> group_by(exp) |> mutate(cdf = ecdf(perc)(perc)) |> ungroup() |> arrange(exp, perc)
p3 <- ggplot(cdf, aes(perc, cdf, color = scenario)) +
  geom_hline(yintercept = 0.95, linetype = "dashed", linewidth = 0.1) + geom_line() +
  scale_color_viridis(option = "C", discrete = TRUE, end = 0.8, name = "Escenario\nclimático") +
  facet_wrap(vars(period), nrow = 1, axes = "all", axis.labels = "margins") +
  ylab(expression(atop("Probabilidad acumulada", "[Pr(X" <= "x)]"))) +
  xlab("Proporción quemada anual (%)") +
  scale_y_continuous(breaks = seq(0, 1, 0.2), limits = c(0, 1.02), expand = c(0.001, 0.001)) +
  nice_theme()
save_fig(p3, "burn_prob_cdf", 16, 6)
seas |> group_by(period, scenario) |>
  reframe(prob = seq(0, 1, 0.05), q = quantile(perc, prob, method = 8)) |>
  pivot_wider(names_from = prob, values_from = q) |>
  write_csv(file.path(out_dir, "burn_prob_quantiles.csv"))

# Maps --------------------------------------------------------------------

bp_maps <- lapply(exps$exp, function(e) {
  r <- rast(file.path(run_dir, "maps", paste0("burn_prob_", e, ".tif"))) * 100
  aggregate(r, 5, mean, na.rm = TRUE)
})
# frame: the buffer's extent, as close to the thesis frame as the v2 landscape allows
frame <- ext(pnnh_buff) + 2000
bp_maps <- lapply(bp_maps, crop, y = frame)
xy_scales <- list(
  scale_x_continuous(breaks = seq(-72, -71, by = 0.5), expand = c(0, 0),
                     labels = function(x) sprintf("%.1f°", x)),
  scale_y_continuous(breaks = seq(-41.5, -40.5, by = 0.5), expand = c(0, 0),
                     labels = function(x) sprintf("%.1f°", x)))
cap_of <- function(r, q = 0.999) quantile(values(r), q, na.rm = TRUE, names = FALSE)
fill_sc <- function(tp, name) scale_fill_viridis(
  option = "F", begin = 1, end = 0.1, na.value = "transparent", limits = c(0, tp),
  oob = scales::squish, name = name)
outl <- function(buffer = TRUE) c(
  list(geom_spatvector(data = pnnh, fill = NA, color = "black", linewidth = 0.2)),
  if(buffer) list(geom_spatvector(data = pnnh_buff, fill = NA, color = "gray20", linewidth = 0.2)))
marks <- function(d = NULL) list(
  ggspatial::annotation_scale(data = d, location = "tr", height = unit(0.7, "mm"),
                              bar_cols = c("grey60", "white"), text_cex = 0.5, line_width = 0.2),
  annotation_north_arrow(data = d, location = "tl", which_north = "true",
    style = north_arrow_orienteering(line_width = 0.2, line_col = "black",
                                     fill = c("grey60", "white"), text_col = "transparent",
                                     text_size = 0),
    width = unit(3, "mm"), height = unit(3, "mm")))

# future periods: four scenarios on one scale, as in the thesis
for(per in c("2040", "2090")) {
  r4 <- rast(bp_maps[match(paste0(per, "_", scens), exps$exp)])
  names(r4) <- sc_names
  d1 <- data.frame(lyr = factor("SSP1-2.6", levels = sc_names))
  p <- ggplot() + geom_spatraster(data = r4, maxcell = 2e6) +
    fill_sc(cap_of(r4), "Probabilidad\nde quema (%)") + facet_wrap(~ lyr) +
    outl() + xy_scales + coord_sf() + map_theme() +
    theme(panel.spacing.y = unit(4, "mm")) + marks(d1) +
    ggtitle(paste0(per, "-", substr(per, 1, 3), "9"))
  save_fig(p, paste0("burn_prob_", per), 13, 18)
  message(per, ": cap ", signif(cap_of(r4), 3), " %, max ", signif(max(values(r4), na.rm = TRUE), 3))
}

# sub-models and modern burn probability
esc_spr <- rast(file.path("files", "fire_regime_simulation", "spread_prob_map_120m.tif"))
ig <- rast(file.path("data", "pnnh_images", "pnnh_ignition_prob_120m_v2.tif"))
v120 <- rast(file.path("data", "pnnh_images", "pnnh_data_120m_buff_10000.tif"))[["veg"]]
mods <- c(ig, esc_spr[["escprob"]], esc_spr[["spreadprob_smc"]]) * 100
mods <- crop(mask(mods, v120, maskvalues = 8:11), frame)
titles <- c("A. Probabilidad relativa de\nignición por humanos",
            "B. Probabilidad relativa de\nignición por rayos",
            "C. Probabilidad de escape", "D. Probabilidad de\npropagación")
ll <- lapply(1:4, function(m) {
  tp <- if(m == 1) cap_of(mods[[m]], 0.99) else if(m == 2) cap_of(mods[[m]]) else max(values(mods[[m]]), na.rm = TRUE)
  message(titles[m], ": scale top ", signif(tp, 3))
  ggplot() + geom_spatraster(data = mods[[m]], maxcell = 2e6) + fill_sc(tp, "%") + outl(FALSE) +
    xy_scales + coord_sf() + map_theme() +
    theme(axis.text = element_blank(), axis.ticks = element_blank()) + labs(title = titles[m])
})
bp_modern <- ggplot() + geom_spatraster(data = bp_maps[[1]], maxcell = 2e6) +
  fill_sc(cap_of(bp_maps[[1]]), "%") + outl() + xy_scales + coord_sf() + map_theme() +
  labs(title = "E. Probabilidad de quema\nanual (1999-2022)") + marks()
p5 <- wrap_plots(c(ll, list(bp_modern)), ncol = 2)
save_fig(p5, "burn_prob_models_modern", 11.2, 21.7)
# Map slides, 16:9 (MapBiomas Fuego workshop): the present on the left, the four scenarios of one
# future period on the right, one colour scale per slide (capped at the 99.9 % quantile of its five
# maps), colour bar below.
for(per in c("2040", "2090")) {
  r_now <- bp_maps[[1]]; names(r_now) <- "1999-2022"
  r4 <- rast(bp_maps[match(paste0(per, "_", scens), exps$exp)]); names(r4) <- sc_names
  tp <- cap_of(c(r_now, r4))
  slide_map <- function(r, title, d_marks = NULL) ggplot() + geom_spatraster(data = r, maxcell = 2e6) +
    fill_sc(tp, "Probabilidad de quema anual (%)") + facet_wrap(~ lyr, nrow = 1) + outl() +
    xy_scales + coord_sf() + map_theme() + labs(title = title) +
    theme(axis.text = element_blank(), axis.ticks = element_blank(),
          plot.title = element_text(size = 17, hjust = 0.5, margin = margin(b = 2)),
          strip.text = element_text(size = 15),
          panel.spacing.x = unit(3, "mm"))
  p_now <- slide_map(r_now, "Presente") +
    marks(data.frame(lyr = factor("1999-2022")))
  p_fut <- slide_map(r4, paste0(per, "-", substr(per, 1, 3), "9"))
  p <- (p_now + p_fut + plot_layout(widths = c(1, 4.2), guides = "collect")) &
    theme(legend.position = "bottom", legend.title = element_text(size = 15, vjust = 0.85),
          legend.text = element_text(size = 13), legend.key.width = unit(2.2, "cm"),
          legend.key.height = unit(4, "mm"))
  save_fig(p, paste0("burn_prob_", per, "_slide_16x9"), 25.4, 14.29)
  message(per, " slide: cap ", signif(tp, 3), " %")
}

message("written to ", out_dir)
