# Regime runs (IGNITION-CHANGE.md, steps 7 and 8): fire seasons with the v2 ignition model,
# the flat 10 km ring, the canonical SMC spread model and one posterior draw per sub-model per
# season (D7). The same runner serves the shift calibration (step 7, modern only) and the
# workshop run (step 8, all 9 experiments: modern 1999-2022 + 4 SSPs x decades 2040s, 2090s).
#
#   REGIME_SHIFT        steps_int_shift (required)
#   REGIME_NAME         run folder name (default: shift_<value>, e.g. shift_-0.95)
#   REGIME_EXPERIMENTS  "modern" (default) or "all" (modern first, then 2040 and 2090 x
#                       ssp126, ssp245, ssp370, ssp585)
#   REGIME_SEASONS      seasons per experiment, a multiple of 100 (default 500)
#   REGIME_CORES        maximum forked workers (default 3; do not raise on the 31 GB machine).
#                       The heaviest futures start lower (cores_start below: 2090 ssp370 and
#                       ssp585 on 2; the thesis ran its futures on 1, "2090 ssp585 used too much
#                       RAM"). A batch with a failed season (worker OOM-killed; workers are
#                       marked to be killed before the master) is redone with one core fewer,
#                       down to 1, and the rest of that experiment keeps the lower count.
#   REGIME_SMOKE=1      a few seasons per experiment to a scratch folder, prints timing
#
# Calibration (step 7), one run per shift value, 500 modern seasons each:
#   tmux new -s calib 'for s in -0.6 -0.95 -1.3; do REGIME_SHIFT=$s Rscript fire_regime/regime_run.R; done 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
#   then Rscript fire_regime/regime_run_summary.R
# Workshop run (step 8), with the calibrated shift:
#   tmux new -s workshop 'REGIME_SHIFT=<shift> REGIME_NAME=workshop REGIME_EXPERIMENTS=all REGIME_SEASONS=2000 Rscript fire_regime/regime_run.R 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
#
# Resumable: each batch of 100 seasons is its own file, existing files are skipped, so after
# a cut just relaunch the same command. Batch seeds depend on run name, experiment and batch.
#
# Reads: everything simulate.R reads (spread: files/hierarchical_model/spread_model_samples.rds;
#   future FWI: data/fwi_projections/fwi_fortnights_standardized/)
# Writes: files/fire_regime_simulation_v2/regime_runs/<name>/settings.rds and
#   <name>/<decade>_<scenario>/batch_XX.rds (modern is 2000_modern)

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
cores0 <- as.integer(Sys.getenv("REGIME_CORES", "3"))
nseasons <- as.integer(Sys.getenv("REGIME_SEASONS", "500"))
run_name <- Sys.getenv("REGIME_NAME", paste0("shift_", shift_chr))
exps_mode <- match.arg(Sys.getenv("REGIME_EXPERIMENTS", "modern"), c("modern", "all"))
bsize <- if(smoke) cores0 else 100
if(!smoke && nseasons %% bsize != 0) stop("REGIME_SEASONS must be a multiple of 100")
nb <- if(smoke) 1 else nseasons / bsize

exps <- data.frame(decade = "2000", scenario = "modern")
if(exps_mode == "all")
  exps <- rbind(exps, expand.grid(scenario = scenarios, decade = decades,
                                  stringsAsFactors = FALSE)[, c("decade", "scenario")])

out_root <- if(smoke) file.path(tempdir(), "regime_smoke", run_name) else
  file.path("files", "fire_regime_simulation_v2", "regime_runs", run_name)
dir.create(out_root, recursive = TRUE, showWarnings = FALSE)

settings <- list(shift = shift, ig_version = "v2", ring = "flat", post_draw = "season",
                 spread_model = "files/hierarchical_model/spread_model_samples.rds (SMC)",
                 modern_years = range(modern_years), dec_years = dec_years, bsize = bsize)
sfile <- file.path(out_root, "settings.rds")
if(file.exists(sfile)) {
  old <- readRDS(sfile)
  if(!identical(old[names(settings)], settings))
    stop(out_root, " holds a run with other settings; use another REGIME_NAME")
} else saveRDS(settings, sfile)

# starting cores of the experiments that burn the most (memory grows with the fires per
# season); the rest start at REGIME_CORES
cores_start <- c("2090_ssp370" = 2, "2090_ssp585" = 2)
mem_avail_gb <- function() tryCatch({
  m <- readLines("/proc/meminfo")
  as.numeric(gsub("\\D", "", m[grep("^MemAvailable", m)])) / 2^20
}, error = function(e) NA)

RNGkind("L'Ecuyer-CMRG")   # independent streams in the forked workers
for(e in seq_len(nrow(exps))) {
  dec <- exps$decade[e]; scen <- exps$scenario[e]
  exp_name <- paste(dec, scen, sep = "_")
  out_dir <- file.path(out_root, exp_name)
  dir.create(out_dir, showWarnings = FALSE)
  cores <- min(cores0, if(exp_name %in% names(cores_start)) cores_start[[exp_name]] else cores0)
  message(sprintf("run %s, %s: shift %.3f, %d batches of %d seasons, %d cores -> %s",
                  run_name, exp_name, shift, nb, bsize, cores, out_dir))
  seed_base <- sum(utf8ToInt(paste(run_name, exp_name))) * 1000
  for(b in 1:nb) {
    fn <- file.path(out_dir, sprintf("batch_%02d.rds", b))
    if(file.exists(fn)) { message(exp_name, " batch ", b, ": exists, skipped"); next }
    repeat {
      set.seed(seed_base + b)
      t0 <- Sys.time()
      res <- if(scen == "modern")
        simulate_fire_year_parallel(bsize, cores, fwi_source = fwi_modern,
                                    steps_int_shift = shift, ig_rate_factor = 1,
                                    ig_version = "v2", ring = "flat", post_draw = "season") else
        simulate_fire_year_parallel(bsize, cores, scenario = scen, decade = dec,
                                    steps_int_shift = shift, ig_rate_factor = 1,
                                    ig_version = "v2", ring = "flat", post_draw = "season")
      # a worker killed mid-batch returns NULL for all its seasons: never save such a batch
      failed <- sum(sapply(res, function(r) is.null(r) || inherits(r, "try-error")))
      if(failed == 0) break
      rm(res); invisible(gc())
      if(cores == 1)
        stop(sprintf("%s batch %02d: %d seasons failed even on 1 core; not saved", exp_name, b, failed))
      cores <- cores - 1
      message(sprintf("%s batch %02d: %d of %d seasons failed (worker OOM-killed? journalctl -k); redoing on %d cores",
                      exp_name, b, failed, bsize, cores))
    }
    saveRDS(res, paste0(fn, ".tmp"))
    file.rename(paste0(fn, ".tmp"), fn)
    dt <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
    ig <- rowSums(sapply(res, function(r) r$ig_count))
    nf <- sum(sapply(res, function(r) length(r$burned_ids_list)))
    burned <- sum(sapply(res, function(r) sum(r$size_fwi_table$size)))
    message(sprintf(
      "%s batch %02d: %d seasons in %.1f min (%.1f s/season wall, %d cores); ignitions h %d, l %d; %d fires spread, %.0f ha burned per season; %.1f GB free after; %s",
      exp_name, b, bsize, dt / 60, dt / bsize, cores, ig[1], ig[2], nf, burned * 0.09 / bsize,
      mem_avail_gb(),
      format(Sys.time(), "%Y-%m-%d %H:%M")))
    rm(res); invisible(gc())
  }
}
if(smoke) message("smoke test written to ", out_root)
