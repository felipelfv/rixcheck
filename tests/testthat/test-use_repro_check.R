test_that("errors without a default.nix", {
  local_project(default_nix = FALSE)
  expect_error(use_repro_check(run = "Rscript analysis.R"), "default.nix")
})

test_that("errors on invalid run argument", {
  local_project()
  expect_error(use_repro_check(run = character(0)))
  expect_error(use_repro_check(run = 1))
})

test_that("writes a workflow with the run commands", {
  local_project()
  path <- expect_invisible(use_repro_check(
    run = c("Rscript analysis.R", "quarto render paper.qmd")))

  expect_identical(path, file.path(".github", "workflows", "repro-check.yml"))
  expect_true(file.exists(path))

  yml <- readLines(path)
  expect_true(any(grepl("nix-build", yml, fixed = TRUE)))
  expect_true(any(grepl(
    "nix-shell default.nix --run 'Rscript analysis.R'", yml, fixed = TRUE)))
  expect_true(any(grepl(
    "nix-shell default.nix --run 'quarto render paper.qmd'", yml, fixed = TRUE)))
  # no leftover template placeholders
  expect_false(any(grepl("{{", yml, fixed = TRUE)))
})

test_that("default schedule is monthly; schedule = NULL drops the cron", {
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R")
  expect_true(any(grepl("cron: '0 8 1 * *'", readLines(path), fixed = TRUE)))

  path <- use_repro_check(run = "Rscript analysis.R", schedule = NULL)
  yml <- readLines(path)
  expect_false(any(grepl("schedule:", yml, fixed = TRUE)))
  expect_false(any(grepl("cron", yml, fixed = TRUE)))
})

test_that("without outputs, no compare script or step is written", {
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R")
  expect_false(file.exists(file.path("tools", "repro-compare.R")))
  expect_false(any(grepl("repro-compare", readLines(path), fixed = TRUE)))
})

test_that("outputs adds the compare script and step", {
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R",
                          outputs = c("results", "data/summary.csv"))

  expect_true(file.exists(file.path("tools", "repro-compare.R")))
  yml <- readLines(path)
  compare <- grep("repro-compare.R", yml, fixed = TRUE, value = TRUE)
  expect_length(compare, 1)
  expect_match(compare, "results data/summary.csv", fixed = TRUE)
  expect_false(grepl("--tolerance", compare, fixed = TRUE))
})

test_that("tolerance is passed through to the compare step", {
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R",
                          outputs = "results", tolerance = 1e-8)
  compare <- grep("repro-compare.R", readLines(path), fixed = TRUE, value = TRUE)
  expect_match(compare, "--tolerance 1e-08", fixed = TRUE)
})

test_that("workflow file name is configurable", {
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R", workflow = "nightly.yml")
  expect_identical(path, file.path(".github", "workflows", "nightly.yml"))
  expect_true(file.exists(path))
})

# The run commands of the workflow, without the fixed "Prepare default.nix
# for CI" step, which has its own test.
workflow_run_steps <- function(path) {
  steps <- yaml::read_yaml(path)$jobs[["repro-check"]]$steps
  steps <- Filter(function(step) is.null(step$name), steps)
  runs <- unlist(lapply(steps, function(step) step$run))
  sub("\n$", "", runs)
}

test_that("commands with YAML-significant characters survive intact", {
  skip_if_not_installed("yaml")
  local_project()
  run <- c("Rscript -e 'cat(\"a: b\")'",
           "Rscript run.R --tag a #1",
           "Rscript -e \"cat('x')\"",
           "Rscript a.R\nRscript b.R",
           "echo $HOME \\1")
  path <- use_repro_check(run = run, schedule = NULL)

  expect_identical(
    workflow_run_steps(path),
    c("nix-build",
      paste0("nix-shell default.nix --run ",
             vapply(run, shQuote, "", type = "sh", USE.NAMES = FALSE))))
})

test_that("the generated workflow has the expected structure", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R", outputs = "results")
  # the handler keeps the "on" key from being read as a YAML 1.1 boolean
  yml <- yaml::read_yaml(path, handlers = list("bool#yes" = function(x) x))

  expect_named(yml$on, c("push", "workflow_dispatch", "schedule"))
  expect_identical(yml$on$schedule[[1]]$cron, "0 8 1 * *")
  expect_identical(yml$jobs[["repro-check"]][["runs-on"]], "ubuntu-latest")
  expect_identical(
    workflow_run_steps(path),
    c("nix-build",
      "git ls-files -z -- results | xargs -0 rm -f --",
      "nix-shell default.nix --run 'Rscript analysis.R'",
      "nix-shell default.nix --run 'Rscript tools/repro-compare.R results'"))
})

test_that("output paths with spaces stay single arguments", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = "Rscript analysis.R",
                          outputs = c("results", "my out/x.csv"))
  inner <- "Rscript tools/repro-compare.R results 'my out/x.csv'"
  expect_identical(
    workflow_run_steps(path)[[4]],
    paste0("nix-shell default.nix --run ", shQuote(inner, type = "sh")))
  expect_identical(
    workflow_run_steps(path)[[2]],
    "git ls-files -z -- results 'my out/x.csv' | xargs -0 rm -f --")
})

test_that("invalid outputs and tolerance are rejected", {
  local_project()
  expect_error(use_repro_check(run = "Rscript a.R", outputs = character(0)))
  expect_error(use_repro_check(run = "Rscript a.R", outputs = 1))
  expect_error(use_repro_check(run = "Rscript a.R", outputs = "r",
                               tolerance = "1e-8"))
  expect_error(use_repro_check(run = "Rscript a.R", outputs = "r",
                               tolerance = -1))
  expect_error(use_repro_check(run = ""))
})

test_that("tolerance without outputs warns", {
  local_project()
  expect_warning(use_repro_check(run = "Rscript a.R", tolerance = 1e-8),
                 "ignored")
})

test_that("tracked outputs are deleted before the run steps by default", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = c("Rscript a.R", "Rscript b.R"),
                          outputs = "results")
  steps <- workflow_run_steps(path)
  clean <- grep("xargs -0 rm -f", steps, fixed = TRUE)
  expect_length(clean, 1)
  expect_lt(clean, min(grep("nix-shell", steps, fixed = TRUE)))
})

test_that("no clean step without outputs or with clean_outputs = FALSE", {
  local_project()
  path <- use_repro_check(run = "Rscript a.R")
  expect_false(any(grepl("rm -f", readLines(path), fixed = TRUE)))
  expect_false(any(grepl("{{", readLines(path), fixed = TRUE)))

  path <- use_repro_check(run = "Rscript a.R", outputs = "results",
                          clean_outputs = FALSE)
  expect_false(any(grepl("rm -f", readLines(path), fixed = TRUE)))
  expect_true(any(grepl("repro-compare.R", readLines(path), fixed = TRUE)))

  expect_error(use_repro_check(run = "Rscript a.R", clean_outputs = NA))
})

test_that("the project root is rejected as an output when cleaning", {
  local_project()
  expect_error(use_repro_check(run = "Rscript a.R", outputs = "."),
               "project root")
  expect_error(use_repro_check(run = "Rscript a.R", outputs = c("res", "./")),
               "project root")
  expect_no_error(suppressMessages(use_repro_check(
    run = "Rscript a.R", outputs = ".", clean_outputs = FALSE)))
})

test_that("outputs that hold files the check needs give a warning", {
  local_project()
  expect_warning(use_repro_check(run = "Rscript a.R", outputs = "tools"),
                 "tools/repro-compare.R")
  expect_warning(use_repro_check(run = "Rscript a.R", outputs = "default.nix"),
                 "default.nix")
  expect_no_warning(suppressMessages(use_repro_check(
    run = "Rscript a.R", outputs = c("results", "./tools2/"))))
})

workflow_steps <- function(path) {
  yaml::read_yaml(path)$jobs[["repro-check"]]$steps
}

test_that("outputs are saved as an artifact by default, as the last step", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = "Rscript a.R", outputs = c("results", "my out"))
  steps <- workflow_steps(path)
  last <- steps[[length(steps)]]

  expect_match(last$uses, "^actions/upload-artifact@")
  expect_identical(last[["if"]], "always()")
  expect_identical(strsplit(last$with$path, "\n")[[1]], c("results", "my out"))
})

test_that("artifacts can name extra files, or be switched off", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = "quarto render paper.qmd",
                          artifacts = "paper.html")
  steps <- workflow_steps(path)
  expect_identical(trimws(steps[[length(steps)]]$with$path), "paper.html")

  path <- use_repro_check(run = "Rscript a.R", outputs = "results",
                          artifacts = NULL)
  expect_false(any(grepl("upload-artifact", readLines(path), fixed = TRUE)))
  expect_false(any(grepl("{{", readLines(path), fixed = TRUE)))

  expect_error(use_repro_check(run = "Rscript a.R", artifacts = 1))
})

test_that("no artifact step without outputs or artifacts", {
  local_project()
  path <- use_repro_check(run = "Rscript a.R")
  yml <- readLines(path)
  expect_false(any(grepl("upload-artifact", yml, fixed = TRUE)))
  expect_false(any(grepl("{{", yml, fixed = TRUE)))
})

test_that("IDEs are stripped from default.nix before the build, as in rix", {
  skip_if_not_installed("yaml")
  local_project()
  path <- use_repro_check(run = "Rscript a.R")
  steps <- workflow_steps(path)
  named <- vapply(steps, function(s) if (is.null(s$name)) "" else s$name, "")
  prepare <- which(named == "Prepare default.nix for CI")
  build <- which(vapply(steps, function(s) identical(s$run, "nix-build"),
                        logical(1)))

  expect_length(prepare, 1)
  expect_lt(prepare, build)
  script <- steps[[prepare]]$run
  expect_match(script, "s/\\brstudioWrapper\\b/rWrapper/g", fixed = TRUE)
  expect_match(script, "s/\\bpositron-bin\\b//g", fixed = TRUE)
  expect_match(script, "s/\\blanguageserver\\b//g", fixed = TRUE)
})
