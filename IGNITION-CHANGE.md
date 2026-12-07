# IGNITION-CHANGE: the spatial ignition rebuild (v2)

Work plan and record for branch **`ignition-rebuild`**. The design is in `docs/ignition-escape.md` →
*Modifications to the spatial ignition models*; this file holds what was decided and done, and what
is left. Script headers cite the step numbers (0 to 12) of its longer earlier form: `git show 408d14f:IGNITION-CHANGE.md`.

- **Goal:** PNNH burn-probability maps from the regime simulator with the rebuilt spatial ignition
  model, as an example for the **MapBiomas Fuego workshop, 2026-12-11** (9 climate experiments:
  modern 1999 to 2022, and 4 SSPs x 2040s, 2090s). Paper figures come later.
- **Status (2026-12-01):** everything for the workshop is produced: model, simulations, maps (approved by
  Iván), thesis figures in Spanish, write-up in `docs/`. **Iván has not yet seen the Spanish figures
  or the write-up.** Nothing is running.
- **Both versions are kept** (Iván, 2026-12-01). **v1** (thesis): `main`, tag
  `pre-ignition-rebuild`. **v2**: this branch. No merge, no renaming of `_v2`, no deletion of v1,
  in code or store. Iván will think about it in depth after the workshop.

---

## Next session starts here

**First: Iván reviews the Spanish figures and the write-up** (produced 2026-12-01, seen only by Claude).
Show him the list below, apply the changes he asks for, and only then close this plan. The
simulations need no re-run. Write-up to review: `docs/fire-regime.md` -> *The v2 regime run* and
`docs/ignition-escape.md` -> *The v2 fit: workflow and results*.

What to tell him when he looks at the figures:

- **Colour caps:** maps are 150 m means capped at the 99.9% quantile (2090: cap 11.8%, maximum 21.9%).
  Ignition panels are park only, the human one capped at its 99% quantile (its mass is in few cells).
- **Escape** is the posterior mean (the thesis panel was a single draw, by a bug). **Spread** is the
  SMC fit. The old caption's "wind fixed at 14.4 km/h" is wrong for that panel: do not reuse it.
- **Lightning share, two definitions:** mean of seasons (as in the thesis), 26% modern to 39% 2090
  ssp585; weighted by burned area, 38% to 56%. "x% of the burned area is from lightning" needs the second.
- **Estimators:** raw means with bootstrap intervals, where the thesis used a beta-binomial. On the
  thesis seasons they agree within 3% for burned proportion, but the raw lightning share is higher in
  2090 ssp370 and ssp585 (37.0 and 36.7, against 33.7 and 34.2): those bars are not strictly comparable.
- The extreme seasons (up to 92% of the park) are not investigated, and may be asked about.

### Figures for the workshop: produced (2026-12-01), to be reviewed

`Rscript fire_regime/ignition_probability_map_v2.R` (~5 min), then `Rscript fire_regime/plots_v2.R` (~4 min)
-> `regime_runs/workshop_shift-1.05/figures_es/` (png and pdf): `burn_prob_models_modern`, `burn_prob_2040`,
`burn_prob_2090`, `burn_prob_mean_comparison`, `burn_prob_light_mean_comparison`, `burn_prob_cdf`,
`burn_prob_means.{csv,tex}`, `burn_prob_quantiles.csv`. Differences with the thesis versions are in the header
of `plots_v2.R`.
**Slides, 16:9** (2026-12-07, same script): `burn_prob_mean_comparison_16x9` (factor vs present over each bar),
`burn_prob_mean_comparison_refs_16x9` (plus other regions' annual burned proportion, sources in the code;
the Chaco 2.65 % is to be confirmed against Ferro et al. 2026), `burn_prob_{2040,2090}_slide_16x9`. On the
notebook, run with `R_LIBS=/usr/local/lib/R/site-library` (a stale dplyr 1.1.4 in the user library breaks tidyterra). The thesis `pnnh_landscape` does not depend on v2.

### After the workshop (only when Iván asks)

- Which version goes forward: keep v2, change it, or merge it. Merging or cleaning up (renaming `_v2`,
  deleting v1) needs his explicit authorisation in that session; the store is not in git, so
  deleted outputs cannot be recovered.
- **Extreme seasons** (some burn most of the park, see *Results*): not investigated. Suspects: the
  season-long parameter draws (D7), the SMC spread fit, extrapolated FWI. The saved batches have
  each season's posterior indices (`post`).
- `sigma_h` sits in the tail of its prior (D3): prior sensitivity, possibly a refit.
- The SMC spread barely depends on `vfi` (mean -0.02, vs 1.24 in the legacy fit): is that wanted?
- No fuel feedback: seasons are independent and the vegetation is fixed.

---

## Rules

1. Work on `ignition-rebuild`; start with `git pull`, finish with commit and push. Update this file.
2. **Nothing in the store is overwritten**: new files get a `_v2` name or go in a `_v2` folder
   (`files/ignition_v2/`, `files/fire_regime_simulation_v2/`, `data/pnnh_images/*_v2.tif*`).
3. Anything derived from individual ignition records goes to `data_private/ignition_v2/`, never to
   `data/` or `files/`.
4. Long runs go in `tmux` after a smoke test. **3 cores at most** (31 GB of RAM), 2 for 2090
   ssp370 and ssp585.

---

## Decisions

| # | Decision (Iván) | Why |
|---|---|---|
| D1 | `tfi` effect soft-clipped, `log plogis(b_c (tfi - tfi_50))`, both causes, only `b_c > 0` estimated | a linear effect extrapolates without bound into the ring's higher terrain (~34x, ~11x with the clip) |
| D2 | `tfi_50` = `max(tfi)` of the background sample = 2.19 | the clip starts where the data end |
| D3 | GP field per cause, Matérn 1.5, `rho` = 30 km, `sigma_c ~ HN(0.75)`, normalised basis (`m = c(-3, rho)`) | human ignitions have coarse structure that roads and vegetation miss |
| D4 | background sample `nland` = 1e4 | no detectable bias, modest noise; 1e5 costs ~10x |
| D5 | flat 10 km ring: counts split by burnable area (43.8%), uniform locations there, location model inside the park only, spatial escape everywhere | the models were fitted inside the park; applying them outside made the thesis border hotspots (confirmed by the ring experiment) |
| D6 | 9 experiments x 2000 seasons at 30 m; maps coarsened, linear scale | same as the thesis; enough for an example |
| D7 | one posterior draw per sub-model per season; fire-level spread effects still drawn per fire | per-fortnight draws average parameter uncertainty away |
| D8 | spread: the canonical SMC fit | it is the paper's model |
| D9 | `steps_int_shift` = **-1.05** (2026-11-28) | calibrated for D8; prefers to overestimate slightly, since the rate rose after 2022 |
| D10 | results approved for the workshop; v1 and v2 both kept, branch separate (2026-12-01) | to be thought through afterwards |

---

## What was done

**Ignition model** (`ignition_escape/ignition_model.stan`, `fit.R`; output `files/ignition_v2/`).
Prior, background and tile checks: `ignition_prior_checks.R`, `ignition_nland_check.R`,
`ignition_tile_check.R`; review figures: `ignition_v2_review.R` (all to `data_private/ignition_v2/`).
Fit: 8 chains, 4.8 h, 0 divergences, max Rhat 1.003. Chi-square over 47 tiles of 15 km, v1 to v2:
human 221 to 34, lightning 45 to 41. `sigma_h` = 2.62 (1.97 to 3.38), `sigma_l` = 0.37 (0.02 to 0.94).
To refit (e.g. a wider `prior_sigma_sd`): evaluate `fit.R` up to `# smodel <- stan_model`, run its
commented fit block in `tmux`, then the tile check and review scripts.

**Ring experiment** (`ring_experiment.R`, `ring_experiment_maps.R`; legacy spread, shift -0.95). Park
burn probability: thesis 0.00098, thesis with the bug fixed 0.00129, v1 + flat ring 0.00101, v2 + flat
ring 0.00096 (observed 0.00099). The border hotspots vanish with the flat ring.

**`simulate.R`:** v2 ignition, flat ring, season draws (`post_draw = "season"`). Bugs fixed: the
ignitable-cell pool mixed two cell numberings (half were NA, the rest skewed north to south),
`pnnh` was never defined, `epost` used `nrow(imod)`. Known thesis bug, not used here: the serial
future loop repeated the same year and climate-member pairs in every batch.

**Calibration** (`regime_run.R`, `regime_run_summary.R`; modern, 500 seasons): shift -0.95 gives
0.00133, -1.1 gives 0.00089, -1.3 gives 0.00070; the log-linear fit crosses the observed value at -1.095.

**Workshop run** (2026-11-28 to 12-01): `files/fire_regime_simulation_v2/regime_runs/workshop_shift-1.05/`,
9 experiments x 20 batches of 100 seasons, all verified. ~9 min per batch in modern, ~44 in 2090 ssp585.
(`regime_runs/workshop/` holds 14 modern batches at -1.1.)

**Maps and comparison** (each ~5 min, `REGIME_NAME=workshop_shift-1.05`), to `.../maps/`:
`regime_run_summary.R`, then `regime_maps.R` (tifs and 9-panel park maps, cap 10% and 1.5%), then
`regime_compare_thesis.R` (long thesis vs new map, points, bars, csv).
Display rule: **linear scale, coarsened**; on a log scale every single fire shows.

### Results

Annual park burn probability in %, mean over 2000 seasons (95% bootstrap interval). Observed
1999 to 2022: 0.099. The thesis run used other ignition and spread models, shift -0.95 and the buggy
cell pool.

| experiment | v2 | thesis | x modern (v2) | worst season, % of park (v2, thesis) |
|---|---|---|---|---|
| modern | 0.103 (0.085 to 0.121) | 0.095 | 1 | 9, 8 |
| 2040 ssp126 | 0.240 (0.184 to 0.315) | 0.193 | 2.3 | 50, 21 |
| 2040 ssp245 | 0.264 (0.212 to 0.328) | 0.209 | 2.6 | 34, 15 |
| 2040 ssp370 | 0.349 (0.280 to 0.435) | 0.247 | 3.4 | 64, 16 |
| 2040 ssp585 | 0.410 (0.331 to 0.506) | 0.245 | 4.0 | 45, 20 |
| 2090 ssp126 | 0.202 (0.163 to 0.243) | 0.128 | 2.0 | 23, 8 |
| 2090 ssp245 | 0.526 (0.443 to 0.611) | 0.419 | 5.1 | 30, 17 |
| 2090 ssp370 | 2.36 (2.04 to 2.68) | 2.27 | 23 | 80, 59 |
| 2090 ssp585 | 4.41 (3.97 to 4.87) | 2.91 | 43 | 92, 60 |

Median seasons are similar in both runs; the v2 means go with a longer upper tail. Spatially, the
thesis hotspots (southern border, enclave on the lake's southern shore) are gone; v2's strongest is
south of the lake, the rest is more even.

### More batches, or resuming a cut run ("go on with the simulations")

1. `tmux ls; ps -C R -o pid,rss,etime`: never launch on top of a live run.
2. Check that every `batch_*.rds` reads and has 100 non-NULL seasons; move bad files away (the
   runner skips whatever exists).
3. From the repo root (a larger `REGIME_SEASONS` adds batches):
   ```
   tmux new -d -s workshop 'REGIME_SHIFT=-1.05 REGIME_NAME=workshop_shift-1.05 REGIME_EXPERIMENTS=all REGIME_SEASONS=2000 Rscript fire_regime/regime_run.R 2>&1 | tee -a files/fire_regime_simulation_v2/regime_runs/run.log'
   ```
4. Watch it: a `CronCreate` check every 20 min (log, workers, memory and swap, OOM kills) and a
   background loop that exits when the tmux session ends. Report batches done, ETA, memory.
