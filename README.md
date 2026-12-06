# rixcheck <img src="man/figures/logo.svg" align="right" height="139" alt="rixcheck hex sticker"/>

<!-- badges: start -->
[![Lifecycle: experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
[![R-CMD-check](https://github.com/felipelfv/rixcheck/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/felipelfv/rixcheck/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

Continuous reproducibility checks for Nix-pinned R projects.

A project whose computational environment is described by a `default.nix`
(for example one generated with [rix](https://docs.ropensci.org/rix/)) makes
a strong promise: the environment can be rebuilt from its description alone,
years later, on any Linux machine. **rixcheck turns that promise into a
routinely tested fact.** It scaffolds a GitHub Actions workflow (and,
optionally, a Dockerfile) that:

1. rebuilds the pinned environment from the committed `default.nix`,
2. re-runs the project's analysis and/or renders its manuscript inside it,
3. optionally compares the freshly produced outputs against the versions
   committed to the repository.

Step 3 upgrades the check's claim from *"this project is executable"* to
*"this project still produces its published numbers, on Linux, from its
recipe."*

## Usage

In a project that already has a `default.nix`:

```r
# Render check only: does the environment build and the manuscript render?
rixcheck::use_repro_check(
  run = "quarto render Manuscript/article.qmd"
)

# Full check: re-run the simulation and verify committed results reproduce
rixcheck::use_repro_check(
  run = c("Rscript Simulation/06_run_all.R",
          "quarto render Manuscript/article.qmd"),
  outputs = "Simulation/results"
)

# A Dockerfile wrapping the same environment, for users without Nix
rixcheck::use_repro_dockerfile(
  run = "quarto render Manuscript/article.qmd"
)
```

Commit the generated files and push. The check runs on every push, on
demand, and (by default) monthly, so the project learns that its recipe has
decayed before a reader does.

### Starting from a session info file

Some projects share only a `sessionInfo.txt` rather than a lockfile. For
those, `sessioninfo2nix()` derives the `rix::rix()` call from that file, so
there is a `default.nix` to check in the first place:

```r
# Inspect the derived call first
rixcheck::sessioninfo2nix("sessionInfo.txt", return_rix_call = TRUE)

# Then write default.nix (further arguments are passed on to rix::rix())
rixcheck::sessioninfo2nix("sessionInfo.txt")
```

It reads the output of either `sessioninfo::session_info()` or base
`sessionInfo()`. The first records its capture date, which is snapped to the
latest rstats-on-nix snapshot on or before it. The second has no date, so
only the R version is pinned. Either way the result is a coherent
environment from around the time of the session, not a copy of the exact
package versions. Packages that `session_info()` lists as installed from
GitHub or GitLab are taken from their repository at the recorded commit.
This needs the rix package installed.

## Design notes

- **The check functions require an existing `default.nix` and never generate
  one.** rix defines the environment; rixcheck proves it still works. Even
  `sessioninfo2nix()` only derives the arguments and leaves the generating
  to `rix::rix()`.
- **Comparisons are bitwise by default.** On a fixed platform (the CI's
  x86-64 Linux) a pinned environment reproduces results to the bit; treat
  that as the expectation, and reserve `tolerance =` for outputs of
  genuinely nondeterministic steps (multithreaded BLAS, parallel RNG).
- **Committed outputs are deleted before the run.** With `outputs` set, the
  workflow first removes the tracked files under those paths, so an output
  the pipeline no longer regenerates fails the check as missing rather than
  passing on its committed copy. Keep inputs and hand-written files out of
  the `outputs` paths, or pass `clean_outputs = FALSE`.
- **Each run shows its result.** With `outputs` set, the run's summary page
  on GitHub Actions lists every compared file and whether it was reproduced,
  so you do not need to open the log.
- **Each run keeps its files.** The outputs a run produced are saved as an
  artifact on its GitHub Actions page, also when the check fails. Add
  rendered documents with `artifacts = c("results", "paper.html")` to look
  at them, and download the Linux-produced outputs from there when you need
  to commit a new reference.
- **Point `outputs` at data files (`.rds`, `.csv`), not rendered PDF/HTML.**
  Rendered documents embed dates and are never bitwise stable; the numbers
  behind them are the thing to check.
- **The platform of record is Linux.** Results produced on macOS may differ
  from the CI's in low-order bits (and, for iterative approximate
  algorithms, beyond them); commit outputs produced by the Linux
  environment where exactness matters.

## License

rixcheck is licensed under the GNU General Public License, version 3 or
later. The workflow files and Dockerfiles it generates in your project are
not covered by that license, and you may use them under any terms you like.

---

The hex sticker incorporates the Nix snowflake from
[nixos-artwork](https://github.com/NixOS/nixos-artwork), © the NixOS
project, used under
[CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/).
