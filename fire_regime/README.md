# fire_regime/: integration & simulation

Integrates the ignition, escape and spread models into the full fire regime simulator, and
runs the scientific simulations/projections (paper 2).

> Full detail: [`../docs/fire-regime.md`](../docs/fire-regime.md).

> **The simulator is being redesigned.** The season loop is moving into C++, and the planned
> `simulator.R` below will be a thin R wrapper over it rather than the simulator itself. Read
> [`../docs/fire-regime.md`](../docs/fire-regime.md) → *Rebuilding the season simulator in C++*
> before touching `simulate.R`: it holds the diagnosis, the decisions taken, and three that
> are still open.

Design intent (keep these separate so the production side can extract cleanly):

- **Recalibration is separate from simulation.** The regime run recalibrates some spread
  parameters for PNNH; that step lives in its own script, not inside the simulation loop.
- **The simulator is a standalone function.** Write the simulator as an importable function
  so production can extract it without the surrounding analysis code.

Planned files (migrated / refactored from the old repo):

| File | Role |
|------|------|
| `recalibrate.R` | Recalibrates spread parameters for the PNNH landscape (separate from the runs) |
| `simulator.R` | The fire regime simulator **as a function** (imports fitted params; production-extractable) |
| `simulate.R` | Runs many simulations for scientific analysis; writes to `files/` |
| `probability_maps.R` | Static fire-probability maps from single-model runs |
| `plots.R` | Visualization utilities for regime results |

v2 (branch `ignition-rebuild`; workflow in [`../docs/fire-regime.md`](../docs/fire-regime.md) → *The v2 regime run*):

| File | Role |
|------|------|
| `regime_run.R` | Runner for calibration and the 9 climate experiments; resumable batches |
| `regime_run_summary.R`, `regime_maps.R`, `regime_compare_thesis.R` | Summary, maps, comparison with the thesis run |
| `ignition_probability_map_v2.R`, `plots_v2.R` | Ignition panels, and the thesis figures for v2 in Spanish |
| `ring_experiment.R`, `ring_experiment_maps.R` | What the treatment of the 10 km ring does |
