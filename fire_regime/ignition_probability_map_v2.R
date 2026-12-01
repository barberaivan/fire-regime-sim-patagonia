# Relative ignition probability maps of the v2 spatial ignition model (soft-clipped tfi + GP
# field), human and lightning, at 120 m, inside the park only: in the 10 km ring the simulator
# places ignitions uniformly (IGNITION-CHANGE.md, D5) and the location model is not used there.
#
# For each posterior draw the intensity is normalised to sum 1 over the ignitable park cells (the
# location probability the simulator samples from), averaged over draws, and scaled to max = 1.
# The thesis map (probability_maps.R) averaged unnormalised intensities and covered the ring too.
#
# Reads: data/pnnh_images/pnnh_data_120m_buff_10000.tif, pnnh_data_summary.rds,
#   files/ignition_v2/{ignition_model_samples,ignition_gp_basis}.rds
# Writes: data/pnnh_images/pnnh_ignition_prob_120m_v2.tif (igprob_h, igprob_l)
# Runtime: a few min. Run from the repo root.

library(tidyverse)
library(terra)
library(rstan)
source(file.path("R", "config.R"))
source(file.path("R", "flammability_indices_functions.R"))

ndraws <- 2000   # of the 8000 posterior draws, evenly spaced
chunk <- 50

pnnh <- vect(file.path("data", "protected_areas", "apn_limites.shp"))
pnnh <- project(pnnh[pnnh$nombre == "Nahuel Huapi", ], "EPSG:5343")
r <- rast(file.path("data", "pnnh_images", "pnnh_data_120m_buff_10000.tif"))
s <- readRDS(file.path("data", "pnnh_images", "pnnh_data_summary.rds"))
dveg <- readxl::read_excel(config$veg_equiv_xlsx, sheet = "Sheet2")
dveg$cnum2[dveg$class1 == "Urban"] <- 1

v <- as.data.frame(values(r))
v$vegetation <- dveg$cnum2[match(v$veg, dveg$cnum1)]
vv <- cbind(vfi = as.vector(vfi_calc(v$vegetation, v$ndvi)),
            tfi = as.vector(tfi_calc(v$elevation, v$aspect, v$slope)),
            drz = (v$dist_roads / 1000 - s$dr_mean) / s$dr_sd,
            dhz = (v$dist_humans / 1000 - s$dh_mean) / s$dh_sd)
in_park <- !is.na(values(rasterize(pnnh, r[[1]]), mat = FALSE))
# ignitable cells as in simulate.R: burnable, not urban, complete predictors
ok <- which(in_park & !is.na(v$vegetation) & v$vegetation < 6 & v$veg != 8 &
              complete.cases(vv))
message(length(ok), " ignitable park cells at 120 m")
vv <- vv[ok, ]

igmod <- readRDS(file.path("files", "ignition_v2", "ignition_model_samples.rds"))
im <- as.matrix(igmod, pars = c("c_vfi_h", "c_vfi_l", "c_tfi_h", "c_tfi_l", "c_dist_h",
                                "c_dist_r", "beta_h", "beta_l"))
rm(igmod); invisible(gc())
im <- im[round(seq(1, nrow(im), length.out = ndraws)), ]
gb <- readRDS(file.path("files", "ignition_v2", "ignition_gp_basis.rds"))
B <- mgcv::PredictMat(gb$sm, as.data.frame(xyFromCell(r, ok))) / gb$scale
bh <- grep("^beta_h\\[", colnames(im)); bl <- grep("^beta_l\\[", colnames(im))
stopifnot(length(bh) == ncol(B), length(bl) == ncol(B))

ph <- pl <- numeric(length(ok))
add <- function(eta) {     # eta: cells x draws -> summed location probabilities
  mx <- apply(eta, 2, max)
  w <- exp(sweep(eta, 2, mx))
  rowSums(sweep(w, 2, colSums(w), "/"))
}
for(i in split(seq_len(ndraws), ceiling(seq_len(ndraws) / chunk))) {
  clip <- function(p) plogis(outer(vv[, "tfi"] - gb$tfi_50, im[i, p]), log.p = TRUE)
  ph <- ph + add(tcrossprod(vv[, c("vfi", "drz", "dhz")], im[i, c("c_vfi_h", "c_dist_r", "c_dist_h")]) +
                   clip("c_tfi_h") + tcrossprod(B, im[i, bh]))
  pl <- pl + add(outer(vv[, "vfi"], im[i, "c_vfi_l"]) + clip("c_tfi_l") + tcrossprod(B, im[i, bl]))
}
ph <- ph / ndraws; pl <- pl / ndraws
stopifnot(abs(sum(ph) - 1) < 1e-6, abs(sum(pl) - 1) < 1e-6)

out <- rast(r[[1]], nlyrs = 2); values(out) <- NA; names(out) <- c("igprob_h", "igprob_l")
m <- matrix(NA_real_, ncell(r), 2); m[ok, 1] <- ph / max(ph); m[ok, 2] <- pl / max(pl)
values(out) <- m
writeRaster(out, file.path("data", "pnnh_images", "pnnh_ignition_prob_120m_v2.tif"),
            overwrite = TRUE, datatype = "FLT4S")
for(k in 1:2) message(names(out)[k], ", % of max, quantiles 50/90/99/99.9: ",
                      paste(signif(100 * quantile(m[ok, k], c(.5, .9, .99, .999)), 3), collapse = " "))
