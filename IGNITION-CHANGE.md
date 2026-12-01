# IGNITION-CHANGE: the spatial ignition rebuild, step by step

A temporary working plan, worked over several Claude sessions. It goes away (step 12) once the new
model is approved, merged and cleaned up. The design behind it is in `docs/ignition-escape.md` →
*Modifications to the spatial ignition models*; this file is only the **order of work, its status,
what was decided and why, and the rules for working it**.

- **Goal:** defensible PNNH burn-probability maps from the regime simulator with the rebuilt
  spatial ignition model, for the **MapBiomas Fuego workshop on 2026-12-11**: all **9 climate
  experiments** (modern 1999 to 2022, and ssp126, ssp245, ssp370, ssp585 x 2040s, 2090s). For the
  workshop they are an example of answering counterfactual questions with the models; the paper
  figures come later, from more batches.
- **Scope:** the spatial ignition model (GP field + soft-clipped `tfi`), the flat 10 km ring, and the
  `simulate.R` changes they need. The C++ simulator redesign is **not** part of this.
- **Git:** branch **`ignition-rebuild`**. `main` is untouched and tagged **`pre-ignition-rebuild`**.

---

## Next session starts here (updated 2026-12-01)

> Step 8 done (180 batches, 2026-12-01 05:40). Step 9 maps and summary made; **waiting for Iván at
> the step 9 GATE**. After it: step 10 (write-up).

### If the run was cut ("go on with the simulations")

(Step 8 is finished: only needed again if more batches are run.)

1. **Is it still running?** `tmux ls; ps -C R -o pid,rss,etime`. If the `workshop` session is alive, do
   **not** launch a second one (memory); skip to 4.
2. **Check the saved batches** (~1 min). Delete nothing without asking Iván; a batch listed as BAD
   must be moved away, or the runner skips it as done:
   ```
   Rscript -e 'fs <- list.files("files/fire_regime_simulation_v2/regime_runs/workshop_shift-1.05", "^batch_.*rds$", recursive = TRUE, full.names = TRUE); for(f in fs) { r <- try(readRDS(f), silent = TRUE); if(!is.list(r) || length(r) != 100 || any(sapply(r, function(x) is.null(x) || inherits(x, "try-error")))) cat("BAD", f, "\n") }; cat(length(fs), "of 180 batches\n")'
   ```
3. **Relaunch** (from the repo root; finished batches are skipped):
   ```
   tmux new -d -s workshop 'REGIME_SHIFT=-1.05 REGIME_NAME=workshop_shift-1.05 REGIME_EXPERIMENTS=all REGIME_SEASONS=2000 Rscript fire_regime/regime_run.R 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
   ```
4. **Watchers** (both die with the Claude session, the run does not): a `CronCreate` job every 20 min
   (tail of `run.log`, tmux and R workers alive, `free -g` and swap, `journalctl -k` OOM kills; 1 or 2
   lines to Iván), and a background Bash loop that exits when the tmux session ends. If the run died:
   plain kill or power cut, repeat from 1; an R error, report to Iván.
5. **Tell Iván** batches done per experiment, ETA, memory; note the relaunch in step 8, commit, push.
6. **When all 180 are there:** stop the watchers, go on to step 9, stop at its gate.

If Iván later wants a different v2 for the paper (e.g. a wider `sigma` prior): edit `prior_sigma_sd` in
`ignition_escape/fit.R`, refit (evaluate `fit.R` up to `# smodel <- stan_model`, then run its
commented fit block; 8 chains, ~4.8 h, in `tmux`), re-run `ignition_tile_check.R` and
`ignition_v2_review.R`, and show him again.

---

## Rules for every Claude session (read before doing anything)

1. **Start:** `git switch ignition-rebuild && git pull`. Read this whole file. Tell Iván in one line
   where we are (the box above) and what it needs from him, before starting work.
2. **Gates.** A step marked **GATE (Iván)** needs his explicit decision or approval. Do the
   preparatory work, show him the result, and **stop**. Never mark a gated step DONE on your own
   judgement, and never start a step that depends on an open gate.
3. **Finish:** when a step is done, in the same session: set its status to `DONE (YYYY-MM-DD)`,
   write under it what was produced (paths), the numbers worth keeping and the decisions with their
   reason, **not the story of how we got there**; update the *Decisions* table and the box above;
   `git commit` and `git push`. A half-done step gets `IN PROGRESS` and one line saying where it
   stopped.
4. **New facts.** If the work shows a `docs/*.md` is wrong, fix it in the same commit.
5. **The `_v2` rule (store files).** Nothing in the store is overwritten. Every file this work writes
   under `data/`, `files/` or `data_private/` gets a `_v2` suffix or goes into a `_v2` folder:

   | Was | Becomes |
   |---|---|
   | `files/ignition/*.rds` | `files/ignition_v2/*.rds` |
   | `files/fire_regime_simulation/` | `files/fire_regime_simulation_v2/` |
   | `data/pnnh_images/<name>.tif(f)` (written by `probability_maps.R`) | `data/pnnh_images/<name>_v2.tif(f)` |
   | anything derived from ignition records | `data_private/ignition_v2/` (**never** in `data/` or `files/`) |

   Scripts on this branch read the `_v2` paths of what this work regenerates and the old paths of
   what it does not touch (escape model, landscapes). Code in git is edited in place.
6. **Long runs** go in `tmux`, after a small smoke test; the step records start time, command and
   expected end.
7. Repo rules still hold: no em dashes, Australian `-ise` in manuscript prose, private data stays
   private (`CLAUDE.md`).

---

## Decisions

| # | Decision | Status | Why |
|---|---|---|---|
| D1 | `tfi` effect: **soft-clip** `log plogis(b_c (tfi - tfi_50))`, `tfi_50` fixed, only `b_c > 0` estimated, **both causes** | DECIDED (Iván, 2026-11-27) | a linear `tfi` effect extrapolates without bound into the ring's higher terrain (factor ~34x at the ring's top `tfi`, ~11x with the clip); same form for both causes is easier to justify |
| D2 | `tfi_50` = `max(tfi)` of the background sample = **2.19**, computed in `fit.R` | DECIDED (Iván, 2026-11-27) | the clip starts where the data end |
| D3 | GP field per cause, Matérn 1.5, **`rho` = 30 km**, `sigma_c ~ HN(0.75)`, basis normalised so `sigma` is the marginal SD | DECIDED (Iván, 2026-11-27) | the tile check (step 2) shows coarse structure in human ignitions that roads and vegetation miss |
| D4 | background sample **`nland` = 1e4** | DECIDED (Iván, 2026-11-27) | step 3: no bias, modest noise; 1e5 would need a new export and ~10x cost |
| D5 | **flat 10 km ring**: each cause's count split by burnable area (ring = 43.8%, binomial thinning of one NB draw), ring locations uniform over burnable cells, location model only inside the park, **escape spatial everywhere** | DECIDED (Iván, 2026-11-27); confirmed by step 5b | the ignition models were fitted inside the park; applying them over the ring concentrates ignitions there (57% of human ignitions in 43.8% of the area) and creates the border hotspots of the thesis map |
| D6 | workshop run: **all 9 experiments** (modern + 4 SSPs x 2 decades), **~2000 seasons each** (more if time allows), 30 m simulation, maps coarsened / linear scale for display; more batches later for the paper | DECIDED (Iván, 2026-11-28; 9 experiments added the same day) | the models were fitted at 30 m; 2000 seasons is what the thesis used, and enough for an example; batches accumulate |
| D7 | **posterior hoist in this pass**: one parameter draw per sub-model (ignition, escape, spread) per season, held for all its fortnights; fire-level spread effects still redrawn per fire | DECIDED (Iván, 2026-11-28) | `docs/fire-regime.md`, DECIDED 3: per-fortnight draws average parameter uncertainty away within a season |
| D8 | spread model for the workshop run: the **canonical SMC** fit | DECIDED (Iván, 2026-11-28) | it is the paper's model; it has never run in the simulator, so `steps_int_shift` is recalibrated in step 7 (the legacy shift `-0.95` does not carry over) |

---

## Steps

### Step 0. Setup: DONE (2026-11-27)

Tag `pre-ignition-rebuild` on `main`, branch `ignition-rebuild`, this file, the pointer in `CLAUDE.md`.

### Step 1. Prior checks: DONE (2026-11-27)

`ignition_escape/ignition_prior_checks.R` (~1 min) → `data_private/ignition_v2/prior_checks/`.
Kept: `tfi` max is 2.19 in the background sample, 1.33 at lightning points, 2.89 in the ring; the
ring holds 43.8% of the burnable area. Two design-doc errors fixed in `docs/ignition-escape.md`:
mgcv `bs = "gp"` needs **`m = c(-3, rho)`** (otherwise it adds an unpenalised linear trend), and the
field does **not** vanish in the ring (marginal SD 0.75 to 1.2 per unit `sigma` there), which is
one more reason for D5.

### Step 2. Observed vs expected ignitions per 15 km tile: DONE (2026-11-27)

`ignition_escape/ignition_tile_check.R` (~30 s per model) →
`data_private/ignition_v2/tile_check/`. Pearson chi-square over 47 tiles (~47 if nothing is
missing), v1: lightning 45 (no field needed), **human 221** (4.7x overdispersed: missing coarse
structure). This is why the field went in (D3). v2 values in step 5.

### Step 3. Background sample size: DONE (2026-11-27)

`ignition_escape/ignition_nland_check.R` (~3 min) → `data_private/ignition_v2/nland_check/`. At
1e4 cells the profile maxima have no detectable bias; Monte Carlo noise is ~0.4 posterior SD for
the human coefficients, 0.08 for lightning. Hence D4.

### Step 4. Stan model and fit script: DONE (2026-11-27)

`ignition_escape/ignition_model.stan` (soft-clipped `tfi`, GP field per cause, non-centred,
log-space likelihood) and `ignition_escape/fit.R` (builds the basis, `k = 30`, checks the
`PredictMat` round trip, computes `tfi_50`, reads/writes `files/ignition_v2/`). The field costs
nothing per gradient (17.9 vs 17.1 ms).

### Step 5. Refit and check: DONE (2026-11-27). GATE passed: Iván approved v2 for the workshop (2026-11-28); he may revisit it for the paper

Fit: `files/ignition_v2/ignition_model_samples.rds` + `ignition_gp_basis.rds`; 8 chains x 1000
draws, 4.8 h; 0 divergences, max Rhat 1.003, min ESS 2290. Rate-model parameters as in v1.

| posterior mean | v1 | v2 |
|---|---|---|
| `c_tfi_h` / `c_tfi_l` | 0.70 / 1.12 (linear) | 2.39 / 1.30 (soft-clip slope) |
| `c_vfi_h` / `c_vfi_l` | 0.64 / 0.22 | 0.41 / 0.21 |
| `c_dist_h` / `c_dist_r` | -0.71 / -14.6 | -0.42 / -11.1 |
| `sigma_h` / `sigma_l` | | 2.62 (1.97 to 3.38) / 0.37 (0.02 to 0.94) |

What Iván should weigh:
- **Fit to the tiles** (in-sample, optimistic): human chi-square 221 → 34, lightning 45 → 41.
- **The human field is large**: +3.7 to -4.2 on the log scale; high north and south-east of the
  lake's southern arm, low in the west and at the southern tip. The lightning field stays near 0.
- **`sigma_h` is far in the tail of its HN(0.75) prior** (tail probability ~5e-4): the data dominate,
  the prior still shrinks it. Option: widen the prior and refit (~5 h). Prior sensitivity is pending
  for the paper anyway.
- **The human elevation effect is ~3x steeper than v1**; the field took part of the road and
  settlement effects. Field and covariates compete only mildly (cor(`sigma_h`, `c_tfi_h`) = 0.15).
- **Cell by cell inside the park** (`relative_intensity_v1_vs_v2_scatter.png`): lightning v1 and v2
  are almost identical (cor 0.95); human intensity of the cells that carry ignitions correlates only
  0.47 (0.78 on the log scale): the field moves ignitions between areas of the park.
- In the simulated burn probability (step 5b), v1 and v2 give the same park total; spatially they
  look alike except one hotspot south of the lake in v2.

Figures: `data_private/ignition_v2/review/` (`ignition_escape/ignition_v2_review.R`, ~2 min) and
`data_private/ignition_v2/tile_check/tile_check_15km_residuals.png`.

### Step 5b. Ring experiment: DONE (2026-11-28)

**Question (Iván):** does the clustering in the thesis burn-probability map come from how ignitions
are placed in the 10 km ring rather than from the ignition model? Annual burn probability in the
park, 1999 to 2022, 1000 seasons per condition, legacy spread model and the thesis shift `-0.95`
(so only ignition placement differs):

| | A: thesis run | A fixed | B | C |
|---|---|---|---|---|
| ignition model / ring | v1 / modelled | v1 / modelled | v1 / flat | v2 / flat |
| cell pool | thesis (buggy) | fixed | fixed | fixed |
| park burn probability (observed 0.00099) | 0.00098 | 0.00129 | 0.00101 | 0.00096 |
| ring share of ignitions, human / lightning | not recorded | 0.57 / 0.53 | 0.44 / 0.43 | 0.44 / 0.43 |
| park burned area from fires started in the ring | 0.26 | 0.19 | 0.06 | 0.12 |

**Answer: yes.** On the thesis-style display (`burn_prob_maps_linear.png`), the hotspots along the
park's southern border and around the enclave on the lake's southern shore stay in A fixed and
**disappear with the flat ring** (B, C). The flat ring also brings the park level to the observed
one without re-tuning. This confirms D5.

**Thesis bug found and fixed in `simulate.R`:** the ignitable cells were `cells_pnnh0[keep]`, which
mixed two cell numberings: half the pool was NA and the rest had a north-south gradient (at 5 km,
0.1 to 0.3 of the burnable cells in the north, 0.6 to 0.8 in the south) and included urban cells.
Now `which(keep)`, also excluding 21.9k cells without VFI. Fixing it alone raises the park level
from 0.00098 to 0.00129 (A vs A fixed): the thesis shift `-0.95` was matched to the buggy pool.
Also fixed: the park polygon `pnnh` was never defined in `simulate.R`; `epost` now `nrow(emod)`.

**How to read these maps:** draw them on a **linear scale**, coarsened. On a log scale every single
fire shows (square, step-limited patches) and the maps look like noise: at 2 km, log maps of
different conditions agree no better than two halves of one condition (cor 0.2 to 0.35). The thesis
maps (`plots.R`) were linear, 2000 seasons per experiment (not 1e4).

Workflow:
1. `tmux new -s ring 'Rscript fire_regime/ring_experiment.R 2>&1 | tee -a files/fire_regime_simulation_v2/ring_experiment/run.log'`
   (B, C and A fixed in turn, 10 batches of 100 seasons each, ~4 to 6 s per season on 3 cores,
   ~4.5 h for the three; resumable: finished batches are skipped, so after a cut just relaunch).
2. `Rscript fire_regime/ring_experiment_maps.R` (~1 min) → maps, log-ratio maps with a split-half
   noise reference, `ring_experiment_summary.csv`, `ring_experiment_agreement_2km.csv`,
   `burn_prob_{A,A_fixed,B,C}.tif`, all in `files/fire_regime_simulation_v2/ring_experiment/`.

Traps: **3 cores max on this machine** (31 GB): forked R workers slowly copy the master's heap, so
the runner trims it before forking (`pnnh_vals` to its 4 used columns, `pnnh_rast` to geometry only);
memory still peaks at ~30 GB. A batch with a failed season (worker OOM-killed) is never saved.

### Step 6. `simulate.R` for the workshop run: DONE (2026-11-28)

- `simulate_fire_season()` gained `post_draw = "season"` (D7, default): the ignition, escape and
  spread posterior indices are drawn once, at the first fortnight, and held for the season; the
  fire-level spread coefficients are still drawn per fire with `mgcv::rmvn` from that draw's
  hyperparameters. `"fortnight"` reproduces the thesis scheme. Each season's output now carries
  `post_draw` and `post` (its three indices).
- D8 needs no code: `simulate.R` already loads the SMC fit; only `ring_experiment.R` overrode it.
  Checked against `spread/validation_simulate.R`: same bounds (`ext_alpha` 50, `ext_beta` 30,
  slope `30 / 0.189`, steps lower 2, upper `stepsU` per draw), same FWI standardisation, same
  `simulate_fire_compare()` call. The SMC and legacy fits differ mostly in the coefficients of
  the spread kernel (e.g. `vfi` mean -0.02 vs 1.24), little in steps (`a` -3.78 vs -3.76).
- **`fire_regime/regime_run.R`**: the runner for steps 7 and 8 (v2, flat ring, SMC, season draws),
  set by env vars `REGIME_SHIFT` (required), `REGIME_NAME`, `REGIME_EXPERIMENTS` (`modern` or
  `all` = the 9), `REGIME_SEASONS` (per experiment), `REGIME_CORES`, `REGIME_SMOKE`; resumable
  batches of 100 under `files/fire_regime_simulation_v2/regime_runs/<name>/<decade>_<scenario>/`;
  refuses to resume a folder with other settings; a batch with an OOM-killed worker is redone
  with one core fewer (down to 1) instead of stopping. Commands in its header.
- **`fire_regime/regime_run_summary.R`**: park burn probability per run with its SE across seasons,
  and the shift that hits the observed value (log-linear fit) → `regime_runs_summary.csv`,
  `calibration_shift.png`.

Cores: the thesis ran the future periods on 1 core ("2090 ssp585 used too much RAM"; the final
experiment loop in `simulate.R` is serial). Modern runs used 3. Here (changed 2026-11-28 on Iván's
warning): 3 cores, except **2090 ssp370 and ssp585, which start on 2** (`cores_start` in
`regime_run.R`); a batch that loses a worker is redone with one core fewer, down to 1; workers
set `oom_score_adj` 800 so the kernel kills a worker, never the master; each batch line logs the
free memory after it. Observed in modern on 3 cores: one worker reached 12 GB RSS. Thesis bug noted, not used here: the serial future loop
used `years[i]`/`simulations[i]` (index within the batch), so every batch repeated the same 100
year x climate-member pairs.

### Step 7. Smoke test and calibration: DONE (2026-11-28). GATE passed: Iván chose shift -1.05

Smoke test passed (2026-11-28, all 9 experiments, 3 seasons each, shift -0.95, ~6 min after a
~3 min setup): ring share 0.436, no errors. Slowest: 2090 ssp585, 55 s/season wall on 3 cores
(~80k ha burned per season in those 3), so the futures dominate step 8's run time.
Calibration is sequential, since each point costs ~45 min: -0.95 first (started 18:08 in tmux
`calib`), then a point on the other side of 0.00099, log-linear interpolation, and one run at
the interpolated value to confirm (Iván delegated the choice, 2026-11-28; he approves on return).
**Prefer shift 0 if it is close** (Iván, 2026-11-28): if the interpolated shift lands near 0,
run 0 too and use it when its burn probability is reasonably close to 0.00099. A model chain
that is almost calibrated without a correction is more elegant, and the target is noisy anyway:
a few large fires after 2022 (two of them) raised the park's annual rate a lot.

| shift | seasons | park burn probability (SE) | ha burned per season (park + ring) |
|---|---|---|---|
| -0.95 | 500 | 0.00133 (0.00018) | 1471 |
| -1.1 | 500 | 0.00089 (0.00016) | 1017 |
| -1.3 | 500 | 0.00070 (0.00009) | 844 |

Per-season park burn probability is very skewed with season draws (90% quantile 0.0041, max
0.048 at -0.95), hence the large SE. Log-linear interpolation: **-1.11**, far from 0, so no
shift-0 run. Confirmation at -1.1: 0.00089, within 1 SE of 0.00099; the 3-point fit gives -1.095.

**Chosen: `steps_int_shift = -1.05`** (Iván, 2026-11-28). Claude first picked -1.1 (the value run);
Iván moved it to -1.05, which by the fit gives ~0.00100 to 0.00105: he prefers to overestimate a
little, since the observed rate is a noisy target and rose after 2022.
Why -1.1 and not the thesis -0.95: the SMC spread fit with season draws burns more at the same
shift (0.00133 at -0.95, vs 0.00096 for condition C with the legacy fit in step 5b). -1.05 would
sit nearer 0.00099 (and the post-2022 rate is higher); the difference is inside the noise. Outputs: `files/fire_regime_simulation_v2/regime_runs/`
(`shift_{-0.95,-1.1,-1.3}/`, `regime_runs_summary.csv`, `calibration_shift.png`).

1. Smoke test: `REGIME_SMOKE=1 REGIME_EXPERIMENTS=all REGIME_SHIFT=-0.95 Rscript fire_regime/regime_run.R`
   (setup ~ a few min, then 3 seasons per experiment).
2. Calibration runs, first guess `-0.6, -0.95, -1.3` x 500 seasons (~45 min each at the step 5b
   speed; the SMC fit may change it), command in the header of `regime_run.R`; then
   `Rscript fire_regime/regime_run_summary.R`. Add a fourth value if the fit has to extrapolate.

Recalibrate `steps_int_shift` for the SMC spread model, with
v2, the flat ring, the fixed cell pool and the hoist all in place, against the observed park burn
probability (0.00099): a few shift values x ~500 seasons each.

**GATE (Iván):** approve the calibration.

### Step 8. Workshop run: DONE (2026-12-01)

Command: `REGIME_SHIFT=-1.05 REGIME_NAME=workshop_shift-1.05 REGIME_EXPERIMENTS=all
REGIME_SEASONS=2000 Rscript fire_regime/regime_run.R`, logging to `regime_runs/run.log`; outputs in
`regime_runs/workshop_shift-1.05/<experiment>/batch_XX.rds`: 9 x 20 batches of 100 seasons, all
verified complete. If it is cut, follow *If the run was cut* at the top (one power cut, 2026-11-30,
resumed from 156 of 180 batches). Minutes per batch: modern 9, 2040s 11 to 13, 2090 ssp126 11,
ssp245 16 (3 cores); 2090 ssp370 ~35, ssp585 ~44 (2 cores). Available memory at the 20 min checks
of the last two experiments went down to 5 GB (2090 ssp585); no batch had to be redone after the
relaunch. A worker that exits early in a batch has just finished its half.

A first launch at -1.1 was stopped for the change of shift; its 14 modern batches (1400 seasons)
stay in `regime_runs/workshop/` (usable as one more calibration point).

### Step 9. Workshop maps: produced 2026-12-01, waiting at GATE (Iván)

1. `Rscript fire_regime/regime_run_summary.R` → `regime_runs/regime_runs_summary.csv`.
2. `REGIME_NAME=workshop_shift-1.05 Rscript fire_regime/regime_maps.R` (~5 min; `REGIME_REPLOT=1`
   redraws from the tifs) → `regime_runs/workshop_shift-1.05/maps/`: `burn_prob_<experiment>.tif`
   (30 m), `burn_prob_park_9_top10.png` and `_top1.5.png` (park only, 9 experiments, one linear
   scale each: no single cap shows both modern and 2090 ssp585), `burn_prob_maps_linear.png`.
3. `REGIME_NAME=workshop_shift-1.05 Rscript fire_regime/regime_compare_thesis.R` (~4 min, after 2) →
   same folder: `compare_thesis_maps.{pdf,png}` (thesis left, new right, one row per experiment),
   `compare_thesis_points.png`, `compare_thesis_bars.png`, `compare_thesis_burned_proportion.csv`.
   Means over seasons with bootstrap 95% intervals for both runs (the thesis beta-binomial means
   differ from the raw ones by < 3%). Medians by season are similar in both runs; the new run's
   higher means come with a longer upper tail.

Annual park burn probability, 2000 seasons each (observed 1999 to 2022: 0.00099). The thesis column
is the old maps' park mean: other ignition and spread models, shift -0.95, buggy cell pool.

| experiment | this run (SE) | x modern | thesis | ha per season, park + ring | max season |
|---|---|---|---|---|---|
| modern | 0.00103 (0.00009) | 1 | 0.00095 | 1159 | 0.09 |
| 2040 ssp126 | 0.00240 (0.00034) | 2.3 | 0.00193 | 2868 | 0.50 |
| 2040 ssp245 | 0.00264 (0.00030) | 2.6 | 0.00209 | 3221 | 0.34 |
| 2040 ssp370 | 0.00349 (0.00042) | 3.4 | 0.00246 | 4206 | 0.64 |
| 2040 ssp585 | 0.00410 (0.00046) | 4.0 | 0.00244 | 4914 | 0.45 |
| 2090 ssp126 | 0.00202 (0.00022) | 2.0 | 0.00128 | 2435 | 0.23 |
| 2090 ssp245 | 0.00526 (0.00044) | 5.1 | 0.00418 | 6281 | 0.30 |
| 2090 ssp370 | 0.0236 (0.0016) | 23 | 0.0227 | 29563 | 0.80 |
| 2090 ssp585 | 0.0441 (0.0023) | 43 | 0.0290 | 54958 | 0.92 |

What Iván should weigh:
- The **shift -1.05 is confirmed**: modern is within 1 SE of the observed value.
- **Extreme seasons**: some single seasons burn most of the park (max column: 92% in 2090 ssp585,
  but also 50 to 64% in some 2040s seasons). The means depend on them; the cause (parameter draws
  held for a season, D7, or extrapolated FWI) has not been checked.
- 2090 ssp370 and ssp585 imply a mean fire interval of ~42 and ~23 years with no fuel feedback
  between seasons (seasons are independent, the vegetation is fixed).
- Pattern: the same hotspots in every experiment (south of the lake, the north-east valley, the
  lake's northern shore); in the 2090s high scenarios the whole park except the high ground.
- No cell burns twice within a season (checked on 2090 ssp585 batch 1).

### Step 10. Write-up: TODO

Procedure and results into `docs/ignition-escape.md` and `docs/fire-regime.md` (as a workflow, per
`CLAUDE.md` → *Roadmap discipline*), including the `simulate.R` bugs found in step 5b and the map
display lesson; delete the corresponding entries from `docs/roadmap.md`; mark migration TODO #7.

### Step 11. Merge: TODO, GATE (Iván)

Only on Iván's approval: `git switch main && git merge --no-ff ignition-rebuild`, push. The code
still reads `_v2` paths until step 12.

### Step 12. ⚠️ DANGEROUS: rename `_v2` to canonical and delete v1: TODO

**Irreversible. The store is not in git: deleted v1 outputs cannot be recovered from the repo.**

Run **only** when Iván writes, in the current session, an explicit authorisation for this step
(for example "I authorise step 12 of IGNITION-CHANGE.md"). Approval of an earlier step, of the
merge, or a general "go ahead" is **not** authorisation. A previous session's authorisation does
not carry over. Never run it as part of another step.

Procedure:
1. List every `_v2` file and folder in `data/`, `files/` and `data_private/`, and every v1
   counterpart that would be deleted, with sizes. Show the list to Iván and wait for his OK on
   that list.
2. Delete the v1 files/folders; rename the `_v2` ones to the canonical names.
3. Repoint every `_v2` path in the code back to the canonical names; `grep -rn "_v2"` comes back
   empty (except history in docs); scripts still parse and source.
4. Before deleting trial code (experiment and review scripts), tag the last commit that has it
   (`git tag ignition-rebuild-trials && git push origin ignition-rebuild-trials`), so it can be
   checked out later even after the branch is deleted.
5. Delete this file and its pointer in `CLAUDE.md`; commit on `main`, push.
