# Roadmap: open tasks

**This is a living document, edited in place.** It holds **only what is still open**: open
items, the next things to do, and decisions that are still pending. It is *not* a record of what
was done: when a task here is finished, the procedure it involved goes into the corresponding
`docs/*.md` (see `CLAUDE.md` → *Roadmap discipline*) and the entry is deleted from here. History
lives in git log and, for the migration, in `docs/migration.md`.

**Last updated:** 2026-12-01 (v2 of the spatial ignition model simulated; the fire-regime C++ redesign
still has three open decisions)

Where finished work is written up:

| Finished | Written up in |
|---|---|
| Repo migration (T0–T12) | `docs/migration.md`, `docs/architecture.md` |
| Landscape preparation, study-area tiles, reduced landscapes, `wind_sd` / WindNinja drift | `docs/data-prep.md` |
| Spread validation: design, run order, results, Figs. 5–7 and S6 (the κ-truncation re-run of 2026-09-07) | `docs/spread.md` |
| Every paper figure's script, and Fig. 1's base layers moving into the store | `docs/spread.md` |
| The manuscript build (two documents, the two-column traps) and what prose is written | `docs/spread.md` → *The manuscript* |
| The four answered questions of 2026-09-02 (shape's 241, the dropped spatial signature, Fig. 1's legend placement, the software citations) | `docs/spread.md` |
| Machine setup (WindNinja build, GEE asset paths) | `README.md` → *Getting started* |
| Splitting the non-public ignition data into its own store (migration TODO #9) | `docs/architecture.md` → *The two stores*, `README.md` → *The two data stores* |
| Splitting the stage-2 hierarchical fit out of its 3,040-line monolith (tech debt #2) | `docs/spread.md` → *Stage 2: the hierarchical fit, in four scripts* |
| The ignition-escape folder's structure: canonical `fit.R` vs. the exploratory ordinal escape variant (migration TODO #6) | `docs/ignition-escape.md`, `ignition_escape/README.md` |

---

## Open items carried from the migration

Full detail in `docs/migration.md`'s TODO register.

- **TODO #7.** The SMC spread model ran in the simulator on branch `ignition-rebuild` (v2:
  `docs/fire-regime.md` -> *The v2 regime run*). Still open: v1 on `main` has not been re-run with it, and
  a re-run could pick up a new PNNH wind field (`docs/data-prep.md` -> *`wind_sd` is frozen*).

### Before the next `simulate.R` re-run

Short, and all of it is independent of the C++ redesign.

Done on `ignition-rebuild`: the `epost` index and the posterior draw per season. Still open:

1. **Take the other cheap fixes while there**: the per-fire `xyFromCell`/`cellFromXY` round trip
   collapses to `spread_row = ignition_row + 186`, the `rbind`/`c()` accumulators grow
   quadratically, and `rm()` on the stanfits after `as.matrix()` saves ~46 MB per worker. Detail
   in `docs/fire-regime.md` → *Order of work* steps 1 to 3.

## Before the MapBiomas workshop (2026-12-11): review the v2 figures

Iván has not yet seen the Spanish figures or the v2 write-up. What to look at, and the caveats:
`IGNITION-CHANGE.md` (branch `ignition-rebuild`) -> *Next session starts here*.

## After the MapBiomas workshop (2026-12-11): which ignition version goes forward

v2 of the spatial ignition model is implemented, fitted and simulated on branch `ignition-rebuild`, and
v1 stays on `main`; both are kept until Iván decides. The questions to think through (extreme
seasons, `sigma_h` prior, weak `vfi` effect in the SMC spread, fuel feedback, merge or not) are in
`IGNITION-CHANGE.md` -> *After the workshop*. Written up in `docs/ignition-escape.md` and
`docs/fire-regime.md`.

## The season simulator moves into C++

Designed, not implemented, and **paused mid-discussion**. The whole discussion (diagnosis, the
six findings from reading `simulate.R` and the `FireSpread` engine, four decisions taken, three
decisions still open, and the order of work) lives in **`docs/fire-regime.md` → *Rebuilding the
season simulator in C++***. Start there; the next session's first job is the three open
decisions (Move A vs Move B, a separate `FireRegimeSim` package or not, header-only vs
registered C-callable).

