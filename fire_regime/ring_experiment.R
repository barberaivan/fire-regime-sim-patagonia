# Ring experiment (IGNITION-CHANGE.md, step 5b): fire seasons 1999-2022 with a flat
# 10 km ring, ignition model v1 (condition B) and v2 (condition C), and "A fixed" (v1,
# modelled ring as in the thesis, but with the fixed ignitable cell pool). Condition A is
# the thesis run (files/fire_regime_simulation/frs_2000_modern_batch_01..10.rds), not re-run.
#
# Legacy (pre-SMC) spread model and the thesis steps shift (-0.95), so A, B and C differ
# only in how ignitions are placed.
#
# Resumable: each batch of 100 seasons is written as its own file, and existing files are
# skipped. After a power cut, just relaunch:
#   tmux new -s ring 'Rscript fire_regime/ring_experiment.R 2>&1 | tee -a files/fire_regime_simulation_v2/ring_experiment/run.log'
# Smoke test (a few seasons per condition, to a scratch folder, prints timing):
#   RING_SMOKE=1 Rscript fire_regime/ring_experiment.R
# Cores: RING_CORES (default 3). Memory peaks at ~27 of 31 GB with 3 workers (each copies
# the 1.1 GB spread landscape); do not raise it on this machine.
#
# Reads: everything simulate.R reads, files/hierarchical_model_legacy_preSMC/
# Writes: files/fire_regime_simulation_v2/ring_experiment/{v1_flat,v2_flat,v1_model}/batch_XX.rds

# simulate.R's setup: functions, data, models (everything before its top-level runs)
sim_lines <- readLines(file.path("fire_regime", "simulate.R"))
stop_at <- grep("^# Small search over intercept-shift space", sim_lines)[1] - 1
eval(parse(text = sim_lines[1:stop_at]))

# legacy spread model, the one the thesis run (and its -0.95 shift) used
smod <- readRDS(file.path("files", "hierarchical_model_legacy_preSMC",
                          "spread_model_samples.rds"))
spost <- dim(smod$fixef)[3]

# Trim the master before forking. R's garbage collector writes to every object it
# scans, so each forked worker slowly copies the master's heap; with the full setup
# (~6 GB) one worker reached 13 GB and was OOM-killed (2026-11-28). The season function
# needs only these four columns and pnnh_rast's geometry.
pnnh_vals <- pnnh_vals[, c("vfi", "tfi", "drz", "dhz")]
pnnh_rast <- rast(pnnh_rast)   # geometry only, drops ~2 GB of in-memory values
rm(pnnh_rast_full, pnnh_rast_veg, keep, cells_pnnh0, igmod, escmod)
invisible(gc())

smoke <- Sys.getenv("RING_SMOKE") == "1"
cores <- as.integer(Sys.getenv("RING_CORES", "3"))
shift <- -0.95
bsize <- if(smoke) cores else 100
nb <- if(smoke) 1 else 10

out_root <- if(smoke) file.path(tempdir(), "ring_smoke") else
  file.path("files", "fire_regime_simulation_v2", "ring_experiment")
conditions <- list(v1_flat = list(ig = "v1", ring = "flat"),
                   v2_flat = list(ig = "v2", ring = "flat"),
                   # "A fixed": the thesis setup with the fixed cell pool
                   v1_model = list(ig = "v1", ring = "model"))

RNGkind("L'Ecuyer-CMRG")   # independent streams in the forked workers
for(ci in seq_along(conditions)) {
  cn <- names(conditions)[ci]
  cond <- conditions[[ci]]
  dir.create(file.path(out_root, cn), recursive = TRUE, showWarnings = FALSE)
  for(b in 1:nb) {
    fn <- file.path(out_root, cn, sprintf("batch_%02d.rds", b))
    if(file.exists(fn)) { message(cn, " batch ", b, ": exists, skipped"); next }
    set.seed(1000 * ci + b)
    t0 <- Sys.time()
    res <- simulate_fire_year_parallel(bsize, cores, fwi_source = fwi_modern,
                                       steps_int_shift = shift, ig_rate_factor = 1,
                                       ig_version = cond$ig, ring = cond$ring)
    # a worker killed mid-batch (e.g. out of memory) returns NULL for all its seasons:
    # never save such a batch; stop, so a relaunch redoes it
    failed <- sum(sapply(res, function(r) is.null(r) || inherits(r, "try-error")))
    if(failed > 0)
      stop(sprintf("%s batch %02d: %d of %d seasons failed (worker killed? check journalctl -k for OOM); not saved",
                   cn, b, failed, bsize))
    # write to a temporary name first, so a cut mid-write never leaves a broken batch
    saveRDS(res, paste0(fn, ".tmp"))
    file.rename(paste0(fn, ".tmp"), fn)
    dt <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
    ig <- rowSums(sapply(res, function(r) r$ig_count))
    igr <- rowSums(sapply(res, function(r) r$ig_count_ring))
    nf <- sum(sapply(res, function(r) length(r$burned_ids_list)))
    message(sprintf(
      "%s batch %02d: %d seasons in %.1f min (%.1f s/season wall); ignitions h %d (ring %.2f), l %d (ring %.2f); %d fires spread; %s",
      cn, b, bsize, dt / 60, dt / bsize, ig[1], igr[1] / ig[1], ig[2], igr[2] / ig[2], nf,
      format(Sys.time(), "%Y-%m-%d %H:%M")))
  }
}
if(smoke) message("smoke test written to ", out_root, " (expected ring share ~", round(ring_share, 3), ")")
