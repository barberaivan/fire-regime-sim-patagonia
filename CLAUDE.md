# CLAUDE.md

Operating rules for Claude Code (and any contributor) working in this repo.
Durable guidance only — keep this an index, not an encyclopedia.

## What this repo is

A spatially explicit **fire regime simulator** for north-western Patagonia (Nahuel
Huapi National Park and surroundings). Three fire sub-models — **ignition**, **escape**,
**spread** — are fitted to data and integrated into one regime simulator used for
scientific projections and, eventually, a production simulation platform.

- **Science side:** two papers — (1) the fire spread model (fitting + validation);
  (2) the fire regime simulator + projections (develops ignition & escape, cites the
  spread paper, runs many simulations).
- **Production side:** the spread engine (`FireSpread`, C++), the fitted parameters as
  input constants, and the whole regime simulator wrapped as an extractable function.

Language stack: **R** for all fitting/simulation/processing; **C++ via Rcpp** for the
spread engine and one in-repo `.cpp`. No Python.

## Repository structure

```
fire-regime-sim-patagonia/
├── R/                 # shared function libraries (no upstream script deps)
├── src/               # C++ (Rcpp) — sample_triplets_weighted.cpp
├── data_prep/         # preprocessing → intermediate data (flammability, FWI, landscapes)
├── spread/            # spread model fitting (ABC-SMC stage 1 + hierarchical fit)
├── ignition_escape/   # ignition + escape model fitting
├── fire_regime/       # integration: recalibration, the simulator function, runs, plots
├── docs/              # deep architectural + computational documentation (see below)
├── manuscript-spread/ # LaTeX sources — paper 1 (spread)
├── manuscript-regime/ # LaTeX sources — paper 2 (regime)
├── data/  → store     # heavy INPUTS  (symlink into the -store folder; gitignored)
├── files/ → store     # heavy OUTPUTS (symlink into the -store folder; gitignored)
└── data_private/      # NON-PUBLIC ignition record (symlink into -store-private; gitignored)
```

Each code folder has a short `README.md` describing its role and planned files.

## Documentation — read the right file

Two tiers: the short per-folder `README.md` (orientation) and the deep `docs/*.md` (detail).
**CLAUDE.md and the root README stay small and point to `docs/`.**

| Doc | Covers |
|-----|--------|
| `docs/roadmap.md` | **Coming back after a break? Start here.** Living doc: **open tasks only** — what is still to do, kept short and edited in place. Nothing finished lives here |
| `docs/architecture.md` | Module map, the **dependency tree**, data flow, canonical pipeline, migration status & tech debt |
| `docs/data-prep.md` | flammability indices, FWI processing, landscape arrays |
| `docs/spread.md` | spread model — ABC-SMC stage 1 + hierarchical fit (paper 1) |
| `docs/ignition-escape.md` | ignition + escape models (paper 2) |
| `docs/fire-regime.md` | integration, recalibration, the simulator, projections (paper 2) |
| `docs/migration.md` | historical changelog of the PhD-repo migration (append-only, not for new work notes) |

`docs/` carries the architectural/computational detail; the papers' **supplementary** carry the
model/statistical detail. Keep them in sync, not duplicated.

### Active work plan: `IGNITION-CHANGE.md`

While **`IGNITION-CHANGE.md`** exists at the repo root, the spatial ignition rebuild is in progress
on branch `ignition-rebuild`. **Every session reads it first**, follows its session rules (find the
current step, respect the GATE steps, mark steps DONE and commit when finished), and writes store
outputs only under `_v2` names. Its step 12 (renaming `_v2` and deleting v1) is **dangerous** and
needs Iván's explicit authorisation in the current session.

### Roadmap discipline

**The roadmap is for open tasks, not for finished ones.** When a task from `docs/roadmap.md` is
finished, in the same session:

1. **Write the procedure into the corresponding `docs/*.md`** — briefly, and as a *workflow*: what
   is downloaded or exported first, which script is run next, what it needs and what it writes,
   how long it takes, and the traps. The test is that a future Iván reads the doc and can say
   "right — first I export this from GEE, then I run that". Results and numbers worth keeping go
   there too.
2. **Delete the entry from the roadmap.** Do not leave a "DONE ✅" block behind; git log and
   `docs/migration.md` are the history. What may stay is a one-line pointer to where it was
   written up.
3. **Ask Iván which doc it belongs in** whenever it is not obvious (e.g. a fact that is half
   method, half machine setup). Do not silently pick.

The reason: the roadmap grew to 400 lines of finished work and stopped being usable as a roadmap.
Keep it short enough to read in one screenful.

## Prior work — PhD thesis

When the user says **"the thesis"**, this is it: Barberá (2025), *El fuego en el norte de la
Patagonia Andina…*, UNCo — <https://github.com/barberaivan/phd-thesis-fire-patagonia>, **local
clone `~/dev/phd-thesis-fire-patagonia`** (the place to read it; it is not in the Insync folder).
In Spanish, LaTeX sources under `tex/secciones/`, plain text and meant to be ingested directly:

| Read | For |
|------|-----|
| `tex/secciones/04_modelos.tex` + `tex/secciones/09_append_modelos.tex` | **chapter 4 + its supplementary** — the older version of ignition/escape/spread and the regime simulator; the main source for both manuscripts |
| `tex/secciones/03_patrones.tex` + `08_append_patrones.tex` | landscape-scale burn-probability patterns (published: Fire Ecology 2025, doi 10.1186/s42408-025-00353-8) |
| `tex/secciones/02_palitos.tex` + `07_append_palitos.tex` | site-scale fuel moisture / microclimate (published: Agric. For. Meteorol. 2023, doi 10.1016/j.agrformet.2022.109289) |
| `tex/secciones/01_introduccion.tex`, `05_discusion.tex`, `00_resumen_ingles.tex` | framing, and the English summary |
| `tex/bibliografia.bib` | the thesis bibliography — reuse entries in the manuscripts |
| `barbera-thesis-2025.pdf` | the defended PDF (233 pp), for figures/layout |

Read it for background, but note what has **changed since** and must not be assumed current:
- the **spread parameter estimation method** changed (thesis → this repo's ABC-SMC + hierarchical fit);
- the **spread model evaluation** is going to change;
- in the regime paper, **a few functions in the spatial ignition model will change**.

## Code + Store — heavy data lives outside git

This repo is **code only**. Heavy data is not in git; it lives in **two** sibling store
folders synced via Insync/Google Drive, symlinked into the repo by **`./setup.sh`** (see
`README.md` → *Getting started* and *The two data stores*, and the strategy doc at
`~/Insync/Claude/repo-store-structure.md`).

| Store | Repo paths | Shareable? |
|-------|-----------|------------|
| `fire-regime-sim-patagonia-store` | `data/`, `files/` | **yes** — the Drive link in the papers |
| `fire-regime-sim-patagonia-store-private` | `data_private/` | **no, never** |

- Run `./setup.sh /path/to/store /path/to/store-private` once per machine; later runs are
  just `./setup.sh`. Both paths are saved to gitignored `.local-paths`. The private store is
  optional (without it, only `ignition_escape/fit.R` and two blocks of `fire_regime/` break).
- Because data is outside git, **uncommitted code is backed up nowhere** — `git commit &&
  git push` often. Work one machine at a time; `git pull` before starting.
- Never commit the `data`/`files`/`data_private` symlinks or `.local-paths` (all gitignored).

## Conventions

- **Working directory is the repo root.** All `file.path("spread", …)` style paths are
  relative to it. Run scripts from the root (the `.Rproj` opens there).
- **External engine dependency:** the spread functions come from the **`FireSpread`** R
  package, a **sibling repo at `../FireSpread`** (`~/dev/FireSpread`, remote
  `barberaivan/FireSpread`). Scripts source its R wrappers and `library(FireSpread)`.
- Prefer functions over top-level scripts; keep MCMC/algorithm cores in `R/`, and keep the
  regime **simulator as a standalone function** so the production side can extract it.
- **Notes to Claude inside the manuscripts.** In the `.tex` sources, a bracketed block that
  starts with `[Claude, …]` is an instruction from Iván about what to write there, not text of
  the paper. The `[` is sometimes alone on its own line; that means the same thing. The block
  may also be a **multi-line LaTeX comment**, one `%` per line:

  ```latex
  % [Claude, do this...
  % and this]
  ```

  Read them, write the requested prose in their place, and delete the block once it is honoured
  (keep it, or leave a `%` comment, if the instruction still needs a decision from him).
- **`[citation]` placeholders.** In the text, `[citation]` marks a spot that needs a reference,
  and a note just below it usually says what should be cited there. Find the reference, add it to
  `references.bib`, and **explain it to Iván in the chat**: why it belongs there and how it
  supports the clause. The ideal citation is another author stating that clause or a closely
  related concept; an example that makes the clause true also works. **Find them by searching
  the web for peer-reviewed articles**, not by mining Iván's existing bibliographies (the
  thesis `.bib`, the manuscript `.bib`): those are for reusing an entry once the right paper is
  known, never for choosing the paper.
- **No em dashes, anywhere.** Not in the manuscripts, not in `docs/`, not in commit messages or
  replies. Use a comma, a colon, parentheses or a new sentence instead. En dashes stay for
  ranges (`1998--2022`) and for paired terms (`wind--slope`).
- **Manuscript spelling is Australian English with -ise** (standardised, summarised,
  marginalised, Normalised Difference Vegetation Index). LaTeX commands (`\begin{itemize}`)
  and the titles of cited works in `references.bib` keep their original spelling.

## GEE Code Editor scripts (separate repo)

Raw per-fire and PNNH exports are built in Google Earth Engine JavaScript, **not** in this repo:

- **Local**: `~/dev/fire_spread-gee/`
- **Remote**: `https://earthengine.googlesource.com/users/Ivan_Barbera/fire_spread`

Files have no extension (they're Code Editor scripts). Key ones: `Landscapes export` /
`Landscapes export BalconGut with distance` (per-fire raw exports), `Landscapes export for
simulation (study area tiles)` (the K latitudinal rectangles covering the whole study area, used
to simulate new fires — the tiling lives only there, and R reads the rectangles back from the
exports), `Landscapes export for signature validation (fires without ignition point)` (reduced
landscapes for the **184** fires the focal export never covered — fire bounds + 150 m instead of
the big rectangle; the spread paper's validation needs only `veg`/`vfi`/`tfi` and the burn mask,
so no ignition point and no WindNinja, and the 57 focal landscapes are reused as they are; it
has a **Python twin**, `python/export_signature_landscapes.py`, which is the one to use for a
whole batch — the Code Editor's "run all tasks" plug-in gives up partway through 184),
`Export data for ignition model and fire regime simulation (PNNH)` (PNNH exports).
This repo does not keep `.js` copies of GEE code — the `fire_spread-gee` repo is the source of
truth.

**Regional vegetation raster** (the `veg` band in every raw export above) is a **cross-repo**
pipeline: `data_prep/vegetation_lara_merge.R` and `data_prep/vegetation_ciefap_merge.R` (in
*this* repo) merge/reclassify the source polygons, uploaded as GEE assets; the GEE script
`Vegetation type image - CIEFAP WWF merge` (in `fire_spread-gee`) mosaics them, patching
pre-2014-burned pixels with Lara cover. See `docs/data-prep.md` for the full chain diagram and
`docs/migration.md` TODO #8 / T12 for how this was traced.

## ⚠️ The non-public ignition data

The PNNH ignition record (Marcelo Bari) and the lightning-ignition database (Thomas
Kitzberger) were provided for this research only and **must never be redistributed**. They,
and everything derived from them, live in the separate `-store-private` folder and are read
through `data_private/ignition/` — never through `data/` or `files/`. When writing any new
file that contains individual ignition records, write it under `data_private/`. The main
store is shareable precisely because a Drive link to it cannot reach that folder; do not
undo that by copying files back. Full rationale in `README.md` → *The two data stores*.

## Status & migration

**Migration complete (T0–T11)** — canonical R/C++ code and heavy data have been copied from the
old PhD repo `~/Insync/Fire spread modelling/fire_spread/` (blueprint: that repo's
`INVENTORY.md`) into this repo/store, renamed to canonical names, and verified (parse, sourcing,
data-loading — not full multi-day fits/simulations end-to-end). Originals are kept until the new
repo is confirmed working, then can be deleted.

**Before trusting the full pipeline's output**, resolve the open items in `docs/migration.md`'s
TODO register — most importantly **#7**: `fire_regime/simulate.R` and `probability_maps.R` now
read the **canonical SMC-fitted** spread model (repointed 2026-07-09; structurally verified
compatible with the legacy fit), but neither script has been **re-run/validated** against it —
existing regime-simulation/probability-map outputs are stale until they are. Also see
`ignition_escape/README.md`: the "fire size" model and the ordinal-class escape model are
abandoned/superseded, not part of the canonical ignition-escape pipeline (binary
`escape_model.stan` is canonical). The full tech-debt and TODO list live in
**`docs/architecture.md` → Migration status & tech debt** and **`docs/migration.md`**.
