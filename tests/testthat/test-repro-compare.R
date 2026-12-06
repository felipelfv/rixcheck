# End-to-end tests of the comparison script that use_repro_check() copies
# into a project. Each test builds a small git repository with committed
# outputs, changes the working tree, and runs the script as CI would.

local_output_repo <- function(env = parent.frame()) {
  skip_on_cran()
  skip_if(Sys.which("git") == "", "git is not available")
  local_project(.local_envir = env)
  # On GitHub Actions this variable is set, and the script would add a table
  # to the summary of the run that is testing the package.
  withr::local_envvar(GITHUB_STEP_SUMMARY = NA, .local_envir = env)
  git <- function(...) system2("git", c(...), stdout = FALSE, stderr = FALSE)
  git("init", "-q", ".")
  git("config", "user.email", "test@example.com")
  git("config", "user.name", "test")
  git("config", "core.autocrlf", "false")

  dir.create("results")
  dir.create("my out")
  dir.create("tools")
  file.copy(system.file("templates", "repro-compare.R", package = "rixcheck"),
            file.path("tools", "repro-compare.R"))
  saveRDS(c(1, 2, 3), file.path("results", "same.rds"))
  saveRDS(c(1, 2, 3), file.path("results", "close.rds"))
  writeLines("x\n1", file.path("results", "table.csv"))
  writeLines("x\n1", file.path("my out", "spaced.csv"))
  git("add", "-A")
  git("commit", "-q", "-m", "baseline")
}

run_compare <- function(...) {
  out <- suppressWarnings(system2(
    file.path(R.home("bin"), "Rscript"),
    c(file.path("tools", "repro-compare.R"), ...),
    stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  list(output = out, status = if (is.null(status)) 0L else status)
}

status_of <- function(res, file) {
  line <- grep(file, res$output, fixed = TRUE, value = TRUE)
  trimws(sub(file, "", line, fixed = TRUE))
}

test_that("identical outputs pass", {
  local_output_repo()
  res <- run_compare("results")
  expect_identical(res$status, 0L)
  expect_true(any(grepl("3 of 3 outputs reproduced", res$output)))
})

test_that("a changed output fails the check", {
  local_output_repo()
  writeLines("x\n2", file.path("results", "table.csv"))
  res <- run_compare("results")
  expect_identical(res$status, 1L)
  expect_identical(status_of(res, "results/table.csv"), "DIVERGE")
  expect_identical(status_of(res, "results/same.rds"), "MATCH (bitwise)")
})

test_that("a deleted output fails the check", {
  local_output_repo()
  unlink(file.path("results", "table.csv"))
  res <- run_compare("results")
  expect_identical(res$status, 1L)
  expect_match(status_of(res, "results/table.csv"), "MISSING")
})

test_that("tolerance applies to .rds files only", {
  local_output_repo()
  saveRDS(c(1, 2, 3 + 1e-10), file.path("results", "close.rds"))

  strict <- run_compare("results")
  expect_identical(strict$status, 1L)
  expect_identical(status_of(strict, "results/close.rds"), "DIVERGE")

  loose <- run_compare("results", "--tolerance", "1e-08")
  expect_identical(loose$status, 0L)
  expect_match(status_of(loose, "results/close.rds"), "within tolerance")

  writeLines("x\n2", file.path("results", "table.csv"))
  expect_identical(run_compare("results", "--tolerance", "1e-08")$status, 1L)
})

test_that("--tolerance without a number is an error", {
  local_output_repo()
  res <- run_compare("results", "--tolerance")
  expect_false(identical(res$status, 0L))
  expect_true(any(grepl("numeric value", res$output)))
})

test_that("paths with spaces are found", {
  local_output_repo()
  res <- run_compare(shQuote("my out/spaced.csv"))
  expect_identical(res$status, 0L)
  expect_true(any(grepl("1 of 1 outputs reproduced", res$output)))
})

test_that("non-ASCII file names are compared, not reported missing", {
  skip_on_os("windows")
  skip_if_not(l10n_info()[["UTF-8"]], "needs a UTF-8 locale")
  local_output_repo()
  name <- file.path("results", "café.csv")
  writeLines("x\n1", name)
  system2("git", c("add", "-A"), stdout = FALSE, stderr = FALSE)
  system2("git", c("commit", "-q", "-m", "more"), stdout = FALSE,
          stderr = FALSE)

  res <- run_compare("results")
  expect_identical(res$status, 0L)
  expect_false(any(grepl("MISSING", res$output)))
})

test_that("the result table is written to the GitHub run summary", {
  local_output_repo()
  summary_file <- withr::local_tempfile()
  withr::local_envvar(GITHUB_STEP_SUMMARY = summary_file)
  writeLines("x\n2", file.path("results", "table.csv"))

  res <- run_compare("results")
  expect_identical(res$status, 1L)
  md <- readLines(summary_file)
  expect_true(any(grepl("2 of 3 outputs reproduced", md)))
  expect_true(any(grepl("`results/table.csv` | DIVERGE", md, fixed = TRUE)))
  expect_true(any(grepl("`results/same.rds` | MATCH (bitwise)", md,
                        fixed = TRUE)))
})

test_that("a file name with a pipe does not break the summary table", {
  skip_on_os("windows")
  local_output_repo()
  writeLines("x\n1", file.path("results", "a|b.csv"))
  system2("git", c("add", "-A"), stdout = FALSE, stderr = FALSE)
  system2("git", c("commit", "-q", "-m", "more"), stdout = FALSE,
          stderr = FALSE)
  summary_file <- withr::local_tempfile()
  withr::local_envvar(GITHUB_STEP_SUMMARY = summary_file)

  expect_identical(run_compare("results")$status, 0L)
  expect_true(any(grepl("`results/a\\|b.csv` | MATCH (bitwise)",
                        readLines(summary_file), fixed = TRUE)))
})

test_that("a summary file that cannot be written does not fail the check", {
  local_output_repo()
  withr::local_envvar(
    GITHUB_STEP_SUMMARY = file.path("no", "such", "folder", "summary.md"))
  res <- run_compare("results")
  expect_identical(res$status, 0L)
  expect_true(any(grepl("3 of 3 outputs reproduced", res$output)))
})

test_that("paths with no tracked files are an error", {
  local_output_repo()
  res <- run_compare("nowhere")
  expect_false(identical(res$status, 0L))
})

test_that("the clean step makes an output that is not regenerated fail", {
  skip_on_os("windows")
  skip_if_not_installed("yaml")
  local_output_repo()
  writeLines("notes", file.path("results", "untracked.txt"))

  # without cleaning, a pipeline that writes nothing still passes
  expect_identical(run_compare("results", shQuote("my out"))$status, 0L)

  path <- suppressMessages(use_repro_check(
    run = "Rscript analysis.R", outputs = c("results", "my out")))
  steps <- unlist(lapply(
    yaml::read_yaml(path)$jobs[["repro-check"]]$steps, function(s) s$run))
  clean <- grep("xargs -0 rm -f", steps, fixed = TRUE, value = TRUE)
  expect_identical(system2("sh", c("-c", shQuote(clean))), 0L)

  expect_false(file.exists(file.path("results", "same.rds")))
  expect_false(file.exists(file.path("my out", "spaced.csv")))
  expect_true(file.exists(file.path("results", "untracked.txt")))

  # the "pipeline" regenerates one file only
  saveRDS(c(1, 2, 3), file.path("results", "same.rds"))
  res <- run_compare("results", shQuote("my out"))
  expect_identical(res$status, 1L)
  expect_identical(status_of(res, "results/same.rds"), "MATCH (bitwise)")
  expect_match(status_of(res, "results/table.csv"), "MISSING")
  expect_match(status_of(res, "my out/spaced.csv"), "MISSING")
})
