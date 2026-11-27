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

---

## Decisions

| # | Decision | Status | Notes |
|---|---|---|---|
| D1 | `tfi` strategy: `tfi_50` fixed, or with a prior | **open** | step 1 figures |
| D2 | `tfi_50` location (and prior SD if strategy 2); which max (background sample or lightning points) | **open** | step 1 |
| D3 | field range `rho` (20 or 30 km) and the half-normal prior SD on `sigma` | **open** | step 1, informed by step 2 |
| D4 | background sample size `nland` | **open** | step 3 |
| D5 | buffer handling: global softmax, per-region allocation, or narrower buffer | **open** | see step 1 finding: the buffer is 64% of burnable area |
| D6 | `nsim` for the workshop run, given 2 to 3 workers on this machine | **open** | step 7 |
| D7 | posterior hoist (one draw per fire-year) in this pass or not | **open** | `docs/fire-regime.md`, DECIDED 3 |

---

## Steps

### Step 0. Setup: DONE (2026-11-27)

Tag `pre-ignition-rebuild` on `main`, branch `ignition-rebuild` (both pushed), this file, the
pointer in `CLAUDE.md`.

### Step 1. Prior-check figures: DONE (2026-11-27), feeds GATE D1 to D3

`ignition_escape/ignition_prior_checks.R` (about 1 min) writes to
`data_private/ignition_v2/prior_checks/`:
`tfi_effect_strategy1_fixed.png`, `tfi_effect_strategy2_prior.png`, `tfi_effect_buffer_share.csv`,
`gp_fields_rho{20,30}km.png`, `gp_marginal_sd_rho{20,30}km.png`.

Findings worth keeping:
- `tfi` max: background sample **2.19**, lightning points **1.33**, simulation landscape **3.18**.
  Lightning ignitions are only 44 known-cause points (plus 142 unknown).
- The **buffer holds 63.9% of the burnable area**. Under the current global softmax it gets
  **75%** of the (tfi-only) lightning mass; soft-clipping at `tfi_50 = max(background)` lowers
  that only to **72%**. So the soft-clip barely moves the buffer share, and per-region allocation
  by area (64%) is not much better. The real lever on the Manso is the **buffer width** (D5).
- **Design-doc error, fixed:** mgcv `bs = "gp"` with positive `m[1]` includes a linear trend
  (`null.space.dim = 2` after absorbing the constant), i.e. two unpenalised, unbounded directions.
  Use **`m = c(-3, rho)`** (Matérn 1.5 without the trend): `null.space.dim = 0`, `S` = identity.
- **Design-doc error, fixed:** the field does **not** vanish in the 10 km buffer. With `rho` 20 to
  30 km its marginal SD there is still 0.75 to 1.2 per unit `sigma`, highest at the northern and
  southern tips (edge effect). So the field does reach the Manso, extrapolated from the southern
  park edge.

**GATE (Iván):** decide D1, D2, D3 (D3 may wait for step 2).

### Step 2. Observed vs expected ignitions per tile: TODO

No refit. Using the **current** posterior and background sample, map observed against expected
ignition counts per 10 to 20 km tile, by cause. Says whether a field is warranted, at what
amplitude and range, and whether the Bariloche mismatch is ignition or escape/suppression.
Output: `data_private/ignition_v2/tile_check/` (figures + table). Also a candidate paper figure.

**GATE (Iván):** read it; confirm the field goes in, and settle D3.

### Step 3. Background sample size: TODO

Fix parameters at the current posterior mean; for `nland` in 5e3, 1e4, 2e4 (all we have: the
background export holds about 24k points before the burnable filter), draw independent subsamples
and compare the spread of `log(theta_land)` with the log-likelihood differences between plausible
`c_dist_r` values. If 2e4 is not enough, going to 1e5 needs a **new GEE export** of background
points (`fire_spread-gee`, the PNNH export script). Also time one gradient evaluation at each size:
the current fit (1e4) took **3.5 h**, and the location part scales linearly with `nland`.

**GATE (Iván):** D4.

### Step 4. Stan model and fit script: TODO

Edit `ignition_escape/ignition_model.stan` and `ignition_escape/fit.R` in place (on the branch):
GP field per cause (shared `rho` and prior), soft-clipped lightning `tfi`, log-space likelihood
(`log_sum_exp`), `X_pop_fi` split into `tfi_pop` / `vfi_pop[y]`, chosen `nland`. Save the `sm`
basis object next to the samples (`files/ignition_v2/gp_basis.rds`) so `simulate.R` uses
`PredictMat` on the same knots. Smoke test: 1 chain, a few iterations; round-trip check of
`PredictMat` on the fitting coordinates.

### Step 5. Refit and check: TODO, then GATE (Iván)

Full fit in `tmux` to `files/ignition_v2/ignition_model_samples.rds`. Diagnostics (Rhat, ESS,
divergences), conditional-effect figures, posterior field maps, posterior vs prior of `sigma` and
`tfi_50`. Sensitivity over two or three `sigma` prior SDs if time allows (otherwise noted as
pending for the paper).

**GATE (Iván):** approve the fitted ignition model.

### Step 6. `simulate.R` changes: TODO

Read `files/ignition_v2/`; field on a ~1 km grid, one matvec per iteration; the buffer handling
chosen in D5; the `epost <- nrow(emod)` fix (`simulate.R:962`); D7 if decided. Outputs to
`files/fire_regime_simulation_v2/`.

### Step 7. Smoke test and recalibration: TODO, then GATE (Iván)

Small `nsim`; recalibrate `steps_int_shift` against the observed PNNH burn probability. Measure
time per simulation. **Timing risk:** the last full run was ~2.5 days at 14 workers, and this
machine only fits 2 to 3 (`docs/fire-regime.md`), so the full `nsim` will not finish by
2026-12-11. Size the workshop run from the measured time (D6).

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
4. Delete this file and its pointer in `CLAUDE.md`; commit on `main`, push.
