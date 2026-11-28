# Modern-period regime run (IGNITION-CHANGE.md, steps 7 and 8): fire seasons 1999-2022
# with the v2 ignition model, the flat 10 km ring, the canonical SMC spread model and one
# posterior draw per sub-model per season (D7). The same runner serves the shift
# calibration (step 7) and the workshop run (step 8): only the env vars change.
#
#   REGIME_SHIFT    steps_int_shift (required)
#   REGIME_NAME     run folder name (default: shift_<value>, e.g. shift_-0.95)
#   REGIME_SEASONS  number of seasons, a multiple of 100 (default 500)
#   REGIME_CORES    forked workers (default 3; do not raise on the 31 GB machine)
#   REGIME_SMOKE=1  a few seasons to a scratch folder, prints timing
#
# Calibration (step 7), one run per shift value, ~500 seasons each:
#   tmux new -s calib 'for s in -0.6 -0.95 -1.3; do REGIME_SHIFT=$s Rscript fire_regime/regime_run.R; done 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
#   then Rscript fire_regime/regime_run_summary.R
# Workshop run (step 8), with the calibrated shift:
#   tmux new -s workshop 'REGIME_SHIFT=<shift> REGIME_NAME=workshop REGIME_SEASONS=2000 Rscript fire_regime/regime_run.R 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
#
# Resumable: each batch of 100 seasons is its own file, existing files are skipped, so after
# a cut just relaunch the same command. Batch seeds depend on the run name and batch number.
#
# Reads: everything simulate.R reads (spread: files/hierarchical_model/spread_model_samples.rds)
# Writes: files/fire_regime_simulation_v2/regime_runs/<name>/batch_XX.rds and settings.rds

# simulate.R's setup: functions, data, models (everything before its top-level runs)
sim_lines <- readLines(file.path("fire_regime", "simulate.R"))
stop_at <- grep("^# Small search over intercept-shift space", sim_lines)[1] - 1
eval(parse(text = sim_lines[1:stop_at]))

# the spread model simulate.R loaded must be the canonical SMC fit (D8)
stopifnot(dim(smod$fixef)[3] == 12000, abs(mean(smod$fixef["vfi", "a", ]) - (-0.017)) < 0.05)

# Trim the master before forking (see ring_experiment.R: forked workers slowly copy the
# master's heap; with the full setup one worker reached 13 GB and was OOM-killed).
pnnh_vals <- pnnh_vals[, c("vfi", "tfi", "drz", "dhz")]
pnnh_rast <- rast(pnnh_rast)   # geometry only
rm(pnnh_rast_full, pnnh_rast_veg, keep, cells_pnnh0, igmod, escmod)
invisible(gc())

shift_chr <- Sys.getenv("REGIME_SHIFT")
if(shift_chr == "") stop("set REGIME_SHIFT (the steps intercept shift)")
shift <- as.numeric(shift_chr)
smoke <- Sys.getenv("REGIME_SMOKE") == "1"
cores <- as.integer(Sys.getenv("REGIME_CORES", "3"))
nseasons <- as.integer(Sys.getenv("REGIME_SEASONS", "500"))
run_name <- Sys.getenv("REGIME_NAME", paste0("shift_", shift_chr))
bsize <- if(smoke) cores else 100
if(!smoke && nseasons %% bsize != 0) stop("REGIME_SEASONS must be a multiple of 100")
nb <- if(smoke) 1 else nseasons / bsize

out_dir <- if(smoke) file.path(tempdir(), "regime_smoke", run_name) else
  file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

settings <- list(shift = shift, ig_version = "v2", ring = "flat", post_draw = "season",
                 spread_model = "files/hierarchical_model/spread_model_samples.rds (SMC)",
                 years = range(modern_years), bsize = bsize)
sfile <- file.path(out_dir, "settings.rds")
if(file.exists(sfile)) {
  old <- readRDS(sfile)
  if(!identical(old[names(settings)], settings))
    stop(out_dir, " holds a run with other settings; use another REGIME_NAME")
} else saveRDS(settings, sfile)

message(sprintf("run %s: shift %.3f, %d batches of %d seasons, %d cores -> %s",
                run_name, shift, nb, bsize, cores, out_dir))
RNGkind("L'Ecuyer-CMRG")   # independent streams in the forked workers
seed_base <- sum(utf8ToInt(run_name)) * 1000
for(b in 1:nb) {
  fn <- file.path(out_dir, sprintf("batch_%02d.rds", b))
  if(file.exists(fn)) { message(run_name, " batch ", b, ": exists, skipped"); next }
  set.seed(seed_base + b)
  t0 <- Sys.time()
  res <- simulate_fire_year_parallel(bsize, cores, fwi_source = fwi_modern,
                                     steps_int_shift = shift, ig_rate_factor = 1,
                                     ig_version = "v2", ring = "flat",
                                     post_draw = "season")
  # a worker killed mid-batch returns NULL for all its seasons: never save such a batch
  failed <- sum(sapply(res, function(r) is.null(r) || inherits(r, "try-error")))
  if(failed > 0)
    stop(sprintf("%s batch %02d: %d of %d seasons failed (worker killed? check journalctl -k for OOM); not saved",
                 run_name, b, failed, bsize))
  saveRDS(res, paste0(fn, ".tmp"))
  file.rename(paste0(fn, ".tmp"), fn)
  dt <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  ig <- rowSums(sapply(res, function(r) r$ig_count))
  nf <- sum(sapply(res, function(r) length(r$burned_ids_list)))
  burned <- sum(sapply(res, function(r) sum(r$size_fwi_table$size)))
  message(sprintf(
    "%s batch %02d: %d seasons in %.1f min (%.1f s/season wall); ignitions h %d, l %d; %d fires spread, %.0f ha burned per season; %s",
    run_name, b, bsize, dt / 60, dt / bsize, ig[1], ig[2], nf, burned * 0.09 / bsize,
    format(Sys.time(), "%Y-%m-%d %H:%M")))
}
if(smoke) message("smoke test written to ", out_dir)
