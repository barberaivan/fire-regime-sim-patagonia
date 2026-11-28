# IGNITION-CHANGE: the spatial ignition rebuild, step by step

A temporary working plan, worked over several Claude sessions. It goes away (step 12) once the new
model is approved, merged and cleaned up. The design behind it is in `docs/ignition-escape.md` →
*Modifications to the spatial ignition models*; this file is only the **order of work, its status,
and the rules for working it**.

- **Goal:** a defensible PNNH burn-probability map from the regime simulator with the rebuilt
  spatial ignition model, for the **MapBiomas Fuego workshop on 2026-12-11**.
- **Scope:** the spatial ignition model only (GP field + soft-clipped lightning `tfi`), plus the
  `simulate.R` changes it needs. The C++ simulator redesign is **not** part of this.
- **Git:** work on branch **`ignition-rebuild`**. `main` is untouched and tagged
  **`pre-ignition-rebuild`** at the starting point.

---

## Rules for every Claude session (read before doing anything)

1. **Start:** `git switch ignition-rebuild && git pull`. Read this whole file. Find the **first
   step whose status is not DONE**: that is where we are. Tell Iván in one line which step that is
   and what it needs from him, before starting work.
2. **Gates.** A step marked **GATE (Iván)** needs his explicit decision or approval. Do the
   preparatory work, show him the result, and **stop**. Never mark a gated step DONE on your own
   judgement, and never start a step that depends on an open gate.
3. **Finish:** when a step is done, in the same session: set its status to `DONE (YYYY-MM-DD)`,
   write under it, in two to five lines, what was produced (paths), the numbers worth keeping and
   any decision taken; update the *Decisions* table; then `git commit` and `git push` on the
   branch. A step that is half done gets `IN PROGRESS` and a line saying exactly where it stopped.
4. **New facts.** If the work shows the design doc is wrong somewhere, fix
   `docs/ignition-escape.md` (or the relevant `docs/*.md`) in the same commit and note it here.
5. **The `_v2` rule (store files).** Nothing in the store is overwritten. Every file this work
   writes under `data/`, `files/` or `data_private/` gets a `_v2` suffix, or goes into a folder
   ending in `_v2`:

   | Was | Becomes |
   |---|---|
   | `files/ignition/*.rds` | `files/ignition_v2/*.rds` |
   | `files/fire_regime_simulation/` | `files/fire_regime_simulation_v2/` |
   | `data/pnnh_images/<name>.tif(f)` (written by `probability_maps.R`) | `data/pnnh_images/<name>_v2.tif(f)` |
   | anything derived from ignition records | `data_private/ignition_v2/` (**never** in `data/` or `files/`) |

   Scripts on this branch **read** the `_v2` paths of anything this work regenerates, and keep
   reading the old paths of what it does not touch (escape model, spread model, landscapes).
   Code in git is edited in place: the branch is its versioning.
6. **Long runs** (refit, simulations) go in `tmux`, after a small smoke test, and the step records
   the start time, the command and the expected end.
7. Repo rules still hold: no em dashes, Australian `-ise` in manuscript prose, private data stays
   private (`CLAUDE.md`).

## Next session starts here (updated 2026-11-28)

1. **Step 5b (ring experiment): runs and maps done**, results in its section. Iván has to read
   them; main finding: at 1000 seasons the spatial pattern is noise, only totals are robust.
2. **Step 5 GATE is still pending.** Iván decides on v2 after seeing step 5b. Material: the step 5
   summary below, `data_private/ignition_v2/review/` (incl. `relative_intensity_v1_vs_v2_scatter.png`:
   inside the park, human intensity of the cells that matter correlates only 0.47 between v1 and
   v2, lightning 0.95) and the tile check. Open points: human `tfi` effect about 3x steeper than
   v1; `sigma_h` = 2.6 far in the tail of HN(0.75).
3. If approved: mark steps 5 and 5b DONE and finish **step 6**; ask Iván for **D7** first.
   If not approved (e.g. a wider `sigma` prior): edit `prior_sigma_sd` in `fit.R`, refit (evaluate
   `fit.R` up to `# smodel <- stan_model`, run its commented fit block, 8 chains, 4.8 h, `tmux`),
   re-run `ignition_tile_check.R` and `ignition_v2_review.R`.
4. Timeline: the workshop run (step 8) must be launched by 2026-12-05; it takes ~2.5 days on 2 to 3
   cores.

---

## Decisions

| # | Decision | Status | Notes |
|---|---|---|---|
| D1 | `tfi` strategy | **DECIDED: soft-clip with `tfi_50` fixed** (Iván, 2026-11-27) | **both cause models** (Iván, 2026-11-27: same form, easier to justify); same `tfi_50` for both; `a_c = -b_c * tfi_50`, only `b_c` estimated (positive) |
| D2 | `tfi_50` location | **DECIDED: `max(tfi)` of the background sample = 2.19** (Iván, 2026-11-27) | computed in `fit.R` from the burnable background cells, not hard-coded |
| D3 | field range and `sigma` prior | **DECIDED: `rho` = 30 km, `sigma_c ~ HN(0.75)`** (Iván, 2026-11-27) | same prior for both causes, separate `sigma_c` and `beta_c`; basis normalised so `sigma` is the marginal SD over the background sample |
| D4 | background sample size `nland` | **DECIDED: 1e4** (Iván, 2026-11-27) | step 3 shows it is adequate |
| D5 | buffer handling | **DECIDED: flat in the 10 km ring** (Iván, 2026-11-27) | ignition counts split by burnable area (ring = 43.8%, binomial thinning of one NB draw); ring locations uniform over burnable cells, no spatial ignition model there; **escape stays spatial in the ring** |
| D6 | `nsim` for the workshop run | **DECIDED: ~2000 seasons** (Iván, 2026-11-28) | more batches later for the paper; maps coarsened / linear scale for display (step 5b) |
| D7 | posterior hoist (one draw per fire-year) in this pass or not | **open** | `docs/fire-regime.md`, DECIDED 3 |

---

## Steps

### Step 0. Setup: DONE (2026-11-27)

Tag `pre-ignition-rebuild` on `main`, branch `ignition-rebuild` (both pushed), this file, the
pointer in `CLAUDE.md`.

### Step 1. Prior-check figures: DONE (2026-11-27), feeds GATE D1 to D3

`ignition_escape/ignition_prior_checks.R` (about 1 min) writes to
`data_private/ignition_v2/prior_checks/`:
`tfi_effect_strategy1_fixed.png`, `tfi_effect_strategy2_prior.png` (natural scale; `_log`
versions too), `tfi_effect_buffer_share.csv`, `gp_fields_rho{20,30}km.png`,
`gp_marginal_sd_rho{20,30}km.png`. The landscape is masked to `pnnh_buff_10000.shp` (the raster
itself is the bounding rectangle; a first version forgot the mask and reported 64%).

Findings worth keeping:
- `tfi` max: background sample **2.19**, lightning points **1.33**, 10 km ring **2.89**.
  Lightning ignitions are only 44 known-cause points (plus 142 unknown).
- The **10 km ring holds 43.8% of the burnable area** (matches `simulate.R`'s constants: 5,622 of
  9,983 km2 burnable is PNNH). Under the current global softmax it gets **53%** of the (tfi-only)
  lightning mass; soft-clipping at `tfi_50 = max(background)` lowers that to **51%**. The soft-clip
  mainly reshapes the intensity *within* the low cells (at the ring's top `tfi` the factor drops
  from ~34x to ~11x), it barely moves the totals; the totals are set by D5.
- **Design-doc error, fixed:** mgcv `bs = "gp"` with positive `m[1]` includes a linear trend
  (`null.space.dim = 2` after absorbing the constant), i.e. two unpenalised, unbounded directions.
  Use **`m = c(-3, rho)`** (Matérn 1.5 without the trend): `null.space.dim = 0`, `S` = identity.
- **Design-doc error, fixed:** the field does **not** vanish in the 10 km buffer. With `rho` 20 to
  30 km its marginal SD there is still 0.75 to 1.2 per unit `sigma`, highest at the northern and
  southern tips (edge effect). So the field does reach the Manso, extrapolated from the southern
  park edge.

**GATE (Iván):** D1, D2, D3 and D5 decided 2026-11-27. Gate closed.

### Step 2. Observed vs expected ignitions per tile: DONE (2026-11-27; v2 re-run with step 5)

`ignition_escape/ignition_tile_check.R` (~30 s per model; runs `fit.R`'s data preparation) writes
`data_private/ignition_v2/tile_check/tile_check_15km_{residuals,counts}.png`, `.csv` and
`_summary.csv`. It evaluates v1 and, once `files/ignition_v2/ignition_model_samples.rds` exists,
v2 too, side by side. 15 km tiles over the fitting extent, 47 tiles with >= 20 background cells,
expected counts averaged over 200 posterior draws.

v1 Pearson chi-square over 47 tiles (about 47 expected with no missing structure): **lightning 45**
(no coarse structure left, so no field needed; consistent with `sigma_l` shrinking), **human 221**
(about 4.7x overdispersed: a few central, north-eastern and southern tiles hold far more human
ignitions than roads and vegetation predict, and the west and the southern tip are over-predicted),
**all causes 350**. This supports the large `sigma_h` seen in the step 4 smoke test.

Original plan for this step:

No refit. Using the **current** posterior and background sample, map observed against expected
ignition counts per 10 to 20 km tile, by cause. Says whether a field is warranted, at what
amplitude and range, and whether the Bariloche mismatch is ignition or escape/suppression.
Output: `data_private/ignition_v2/tile_check/` (figures + table). Also a candidate paper figure.

**GATE (Iván):** read it; confirm the field goes in, and settle D3.

### Step 3. Background sample size: DONE (2026-11-27), D4 = 1e4

`ignition_escape/ignition_nland_check.R` (~3 min; runs `fit.R`'s data preparation, no fit) writes
`data_private/ignition_v2/nland_check/{nland_check.csv, nland_check.png}`. All other parameters at
the posterior mean, one parameter profiled at a time, 40 independent subsamples per size, against
the reference using all **22,434** available background cells.

| parameter | posterior SD | MC SD of the profile max at 5e3 / **1e4** / 2e4 | bias at 1e4 |
|---|---|---|---|
| `c_dist_r` | 1.54 | 0.80 / **0.55** / 0.13 | 0.02 posterior SD |
| `c_tfi_h` | 0.15 | 0.10 / **0.06** / 0.02 | none |
| `c_tfi_l` | 0.19 | 0.03 / **0.015** / 0.004 | none |

The feared Jensen bias does not show up: at 1e4 it is negligible. The noise is real but modest:
about 0.4 posterior SD for the human-model coefficients (a fixed subsample shifts them by that
much, once), 0.08 for lightning. (The 2e4 rows understate noise: 2e4 of 22,434 is mostly the same
cells.) 1e5 would need a new GEE export and ~10x the location-model cost. Kept at 1e4 by Iván's
preference; the design doc's case for 1e5 is answered here.

### Step 4. Stan model and fit script: DONE (2026-11-27)

`ignition_model.stan` rewritten (soft-clipped `tfi` in both causes with fixed `tfi_50`, GP field
per cause, non-centred, `sigma_c ~ HN(0.75)`, log-space likelihood); `fit.R` builds the basis
(`k = 30`, 29 columns after the constraint, checks `S` = identity and the `PredictMat` round trip),
computes `tfi_50 = max(pop$tfi)`, and saves/reads `files/ignition_v2/`. Smoke test (1 chain,
100 warmup + 50 sampling, 23 min): gradient **17.9 ms vs 17.1 ms** for the v1 model, so the field
costs nothing; no divergences. About 9 s per iteration (~500 leapfrog steps; v1 averaged ~300), so
the full fit (8 chains x 2500) is roughly **6 to 7 h**.

First look (short chain, not a result): the **human field wants a large amplitude**, `sigma_h`
about 2.6 (3.4 prior SDs out under HN(0.75)), and with it `c_tfi_h` rises from 0.70 to ~2.3 while
`c_dist_h` (-0.71 to -0.39), `c_dist_r` (-14.6 to -11) and `c_vfi_h` (0.64 to 0.40) shrink. The
lightning field stays small (`sigma_l` ~0.33). To check in step 5: whether the field is competing
with the covariates (step 2's tile map would show what it is absorbing).

The topography conditional-effect plot in `fit.R` now uses the soft-clipped form (2026-11-27).

Original plan for this step:

Edit `ignition_escape/ignition_model.stan` and `ignition_escape/fit.R` in place (on the branch):
GP field per cause (shared `rho` and prior), soft-clipped lightning `tfi`, log-space likelihood
(`log_sum_exp`), `X_pop_fi` split into `tfi_pop` / `vfi_pop[y]`, chosen `nland`. Save the `sm`
basis object next to the samples (`files/ignition_v2/gp_basis.rds`) so `simulate.R` uses
`PredictMat` on the same knots. Smoke test: 1 chain, a few iterations; round-trip check of
`PredictMat` on the fitting coordinates.

### Step 5. Refit and check: fit and checks DONE (2026-11-27), waiting at GATE (Iván)

Fit: `files/ignition_v2/ignition_model_samples.rds` (+ `ignition_gp_basis.rds`), 4.8 h, 8 chains x
1000 draws. 0 divergences, 0 max-treedepth hits, max Rhat 1.003, min ESS 2290, BFMI 0.81 to 0.91.
Rate-model parameters unchanged from v1 (as they should be).

Spatial parameters, v1 -> v2 (posterior mean):

| | v1 | v2 |
|---|---|---|
| `c_tfi_h` | 0.70 (linear) | 2.39 (soft-clip slope) |
| `c_tfi_l` | 1.12 (linear) | 1.30 (soft-clip slope) |
| `c_vfi_h` / `c_vfi_l` | 0.64 / 0.22 | 0.41 / 0.21 |
| `c_dist_h` / `c_dist_r` | -0.71 / -14.6 | -0.42 / -11.1 |
| `sigma_h` | | 2.62 (1.97 to 3.38) |
| `sigma_l` | | 0.37 (0.02 to 0.94) |

Checks:

- Tile check (in-sample, so optimistic for v2), Pearson chi-square over 47 tiles: human 221 -> 34,
  lightning 45 -> 41, all causes 350 -> 57.
- Human field: high (up to +3.7) over two blocks, north of the lake's southern arm and the
  south-east of it, low (to -4.2) in the west and the southern tip; posterior SD largest (> 2) at the
  data-free northern tip, where covariates already make the intensity negligible. The lightning
  field stays near zero (posterior mean within +-0.4).
- `sigma_h` is far beyond its HN(0.75) prior (prior tail probability about 5e-4): the data
  dominate, and the prior shrinks it somewhat. `sigma_l` is close to its prior.
- Competition: posterior cor(`sigma_h`, `c_tfi_h`) = 0.15; over cells, cor(field_h, tfi) = -0.21.
  Mild, but the human elevation effect is about 3x steeper than v1 inside the park's range, partly
  compensated by the field being higher at mid-elevation hotspots. The field also took some of the
  road and settlement effects (both weaker).
- Human ignitions concentrate a bit more: share in the top 10% of cells 0.90 -> 0.95.

Script: `ignition_escape/ignition_v2_review.R` (~2 min) writes
`data_private/ignition_v2/review/{field_posterior,relative_intensity_v1_v2,conditional_effects_v1_v2,sigma_prior_posterior}.png`.
Not done: the `sigma` prior sensitivity (pending for the paper). `fit.R`'s own prediction section was
not run, since it writes to `ignition_escape/figures/` under v1 names.

Original plan for this step:

Full fit in `tmux` to `files/ignition_v2/ignition_model_samples.rds`. Diagnostics (Rhat, ESS,
divergences), conditional-effect figures, posterior field maps, posterior vs prior of `sigma` and
`tfi_50`. Sensitivity over two or three `sigma` prior SDs if time allows (otherwise noted as
pending for the paper).

**GATE (Iván):** approve the fitted ignition model.

### Step 5b. Ring experiment: burn probability with a flat ring, v1 vs v2: IN PROGRESS (started 2026-11-28), feeds the step 5 GATE

Iván's hypothesis (2026-11-28): the spatial clustering in the thesis burn-probability map comes from
how ignitions are placed in the 10 km ring, not from the ignition model. So, before approving v2,
compare three burn-probability maps of the park, period 1999 to 2022:

| Condition | Ignition model | Ring | Source |
|---|---|---|---|
| A | v1 | modelled (global softmax over park + ring, as in the thesis) | thesis batches `files/fire_regime_simulation/frs_2000_modern_batch_01..10.rds` (1000 seasons; reused, not re-run) |
| A fixed | v1 | modelled, as A, but with the fixed cell pool (see the bug below) | new run, `ring_experiment/v1_model/` |
| B | v1 | flat (D5) | new run |
| C | v2 | flat (D5) | new run |

Expected (Iván): B and C differ from A, but not from each other.

Settings (decided by Iván, 2026-11-28):
- **Legacy spread model** (`files/hierarchical_model_legacy_preSMC/spread_model_samples.rds`), the
  one the thesis used, so the thesis shift **`steps_int_shift = -0.95` stays valid**. No
  re-tuning of the intercept here (it was chosen in the thesis from 500 seasons per shift value).
- **1000 seasons per condition** (the thesis modern map used 2000; A uses its first 1000 so the
  three maps have the same Monte Carlo noise).
- Flat ring as in D5: one NB draw per cause, binomial split by burnable area (ring share of the
  burnable cells), uniform location among the ring's burnable cells, escape model unchanged
  (spatial everywhere). Inside the park: v1 or v2 location model (v2 = soft-clipped `tfi` +
  GP field, evaluated with `PredictMat` at the candidate cells).

Code:
- `fire_regime/simulate.R`: `simulate_fire_season()` (and its wrappers) gets two switches,
  `ig_version = "v1"/"v2"` and `ring = "model"/"flat"`; defaults reproduce the thesis. Also the
  `epost` fix (`nrow(emod)`). This is most of step 6's code.
- `fire_regime/ring_experiment.R`: evaluates `simulate.R`'s setup (up to the intercept search),
  swaps in the legacy spread model, and runs B and C in batches of 100 seasons to
  `files/fire_regime_simulation_v2/ring_experiment/{v1_flat,v2_flat}/batch_XX.rds`.
  **Resumable:** existing batch files are skipped, so after a power cut just relaunch it.
- `fire_regime/ring_experiment_maps.R`: the three maps (park only, same colour scale), plus a table
  of mean burn probability in the park and the share of escaped fires and burned area that start in
  the ring. Writes to `files/fire_regime_simulation_v2/ring_experiment/`.

**Thesis bug found and fixed (2026-11-28).** `simulate.R` built the ignitable pool as
`cells_pnnh0[keep]`, indexing the buffer's cell list with a mask over the full grid. Half the pool
was NA (weight 0), and the rest was a thinned set of buffer cells (21.7k urban cells included) with
a **north-south gradient**: at 5 km, 0.1 to 0.3 of the burnable cells in the north, 0.6 to 0.8 in
the south. The thesis runs, condition A included, therefore pushed ignitions southwards by up to
about 3 to 4x. Fixed to `which(keep)`. B and C use the fixed pool, so **A differs from B/C in two
things** (ring and pool); an extra condition "A fixed" (v1, modelled ring, fixed pool, to
`ring_experiment/v1_model/`) would separate them: **added** (Iván, 2026-11-28), queued after B and C. `pnnh` (the park
polygon) was also never defined in `simulate.R` (it lived in the thesis session); added.

First launch (11:11) crashed after ~10 min: 21.9k burnable cells have no VFI; the location
model gives them weight 0, but the flat ring drew one uniformly and its escape probability was NA.
Those cells are now dropped from the pool. Relaunched at the time given below.

Second launch (11:22): one of the 3 workers was **OOM-killed** at 11:27 (13 GB). R's garbage
collector touches every object, so forked workers slowly copy the master's heap (~6 GB with the full
setup). The batch was saved with 33 NULL seasons (moved out of the store). Fixes in
`ring_experiment.R`: the master is trimmed before forking (`pnnh_vals` to its 4 used columns,
`pnnh_rast` to geometry only), and a batch with any failed season is never saved (the script stops;
relaunch redoes it). If it is OOM-killed again, relaunch with `RING_CORES=2`.

Smoke test: ring share 0.437; ~7 s per season wall on 3 cores; memory peaks at ~27 of 31 GB with 3
workers, so **3 cores max** on this machine.

Status: **runs and maps done (2026-11-28 17:00)**, waiting for Iván's reading (it feeds the step 5
GATE). Outputs in `files/fire_regime_simulation_v2/ring_experiment/`: `burn_prob_maps.png`,
`burn_prob_log_ratios.png` (last panel: split-half noise reference), `burn_prob_{A,A_fixed,B,C}.tif`,
`ring_experiment_summary.csv`, `ring_experiment_agreement_2km.csv`. Maps script: ~40 s.

| | A (thesis) | A fixed | B (v1 flat) | C (v2 flat) |
|---|---|---|---|---|
| park burn probability (observed 0.00099) | 0.00098 | 0.00129 | 0.00101 | 0.00096 |
| ring share of ignitions, human / lightning | n/a | 0.57 / 0.53 | 0.44 / 0.43 | 0.44 / 0.43 |
| share of park burned area from fires started in the ring | 0.26 | 0.19 | 0.06 | 0.12 |

- **The spatial pattern at 1000 seasons is Monte Carlo noise.** Correlation of log burn probability
  at 2 km between any two conditions is 0.22 to 0.35, the same as between the two halves of one
  condition (0.20 to 0.36). The maps show where a few large (square-edged, step-limited) fires
  happened, not the conditions. So B vs C, or any spatial claim, cannot be judged from these maps.
  Spearman-Brown from the split-half (~0.25 per 500 seasons): a 2 km map reliable at 0.8 needs
  ~6000 seasons, at 0.9 ~13,500 (rough).
- What is robust are the totals: the pool bug lowered the park level by ~25% (A fixed vs A, 0.00129
  vs 0.00098: the bug wasted ignitions on NA cells, and under-ignited the north); with the fixed pool,
  the modelled ring sends 57% of human ignitions to the ring (43.8% of the burnable area), and the
  flat ring brings the park level back to the observed one (0.00101) with no re-tuning. The share of
  park burned area coming from ring fires falls from 0.19 to 0.06 to 0.12 (noisy).
- **Display matters (Iván's question, 2026-11-28).** The thesis maps (`plots.R`) use a linear %
  scale over park + buffer, from 2000 seasons. On that scale a single fire (0.05 to 0.1 %) is near
  the background colour, so the square, step-limited fires vanish and only overlaps show. The log
  scale above makes every fire visible. `burn_prob_maps_linear.png` redraws all conditions in the
  thesis style next to the thesis map: A looks like the thesis map (it is half of it; 2 km log
  cor 0.85).
- **Read on the linear display:** the thesis hotspots along the park's southern border and around the
  enclave on the lake's southern shore persist in A fixed (so they come from the modelled ring, not
  from the pool bug) and **disappear with the flat ring (B, C)**, as Iván expected. B and C look
  alike except one hotspot south of the lake in C, where the v2 human field is high (could be the
  field or noise; not decidable at 1000 seasons).
- The thesis used **2000 seasons per experiment** (thesis caption: "2000 iteraciones"; 20 batches of
  100), not 1e4. The scenarios looked alike because they share the strong ring-driven hotspots.
- **Decision (Iván, 2026-11-28):** simulations stay at 30 m (the models were fitted at that scale);
  maps are coarsened / drawn on a linear scale for display. For the workshop the result is an
  example of a counterfactual question answered with the models, so **~2000 seasons** (a bit more if
  time allows) is enough; more batches are added later for the paper figures (batches are
  independent files, so they just accumulate). This settles D6 for the workshop run.

### Step 6. `simulate.R` changes: TODO

Read `files/ignition_v2/`; field on a ~1 km grid, one matvec per iteration, **inside PNNH
only**; the flat ring of D5 (two cell pools, counts by binomial thinning, uniform location in the
ring, escape model unchanged everywhere); the `epost <- nrow(emod)` fix (`simulate.R:962`); D7 if decided. Outputs to
`files/fire_regime_simulation_v2/`.

### Step 7. Smoke test and recalibration: TODO, then GATE (Iván)

Small `nsim`; recalibrate `steps_int_shift` against the observed PNNH burn probability. Measure
time per simulation. The last full run took ~2.5 days on this machine (2 to 3 workers), so a full
run fits before 2026-12-11 if launched by step 8's date; size it from the measured time (D6).

**GATE (Iván):** approve calibration and D6.

### Step 8. Workshop run: TODO

Launch by **2026-12-05** at the latest. `tmux`, outputs in `files/fire_regime_simulation_v2/`.

### Step 9. Burn-probability map for the workshop: TODO, then GATE (Iván)

`probability_maps.R` / `plots.R` on the `_v2` outputs. Buffer masked. Side-by-side with the thesis
(v1) map if useful.

### Step 10. Write-up: TODO

Procedure and results into `docs/ignition-escape.md` and `docs/fire-regime.md` (as a workflow, per
`CLAUDE.md` → *Roadmap discipline*); delete the corresponding entries from `docs/roadmap.md`; mark
migration TODO #7 accordingly.

### Step 11. Merge: TODO, GATE (Iván)

Only on Iván's approval of the new model: `git switch main && git merge --no-ff ignition-rebuild`,
push. After the merge the code still reads `_v2` paths; that is fixed in step 12.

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
4. Before deleting trial code (experiment scripts, review scripts), tag the last commit that has
   it, e.g. `git tag ignition-rebuild-trials && git push origin ignition-rebuild-trials`, so it can
   be checked out later even after the branch is deleted.
5. Delete this file and its pointer in `CLAUDE.md`; commit on `main`, push.
