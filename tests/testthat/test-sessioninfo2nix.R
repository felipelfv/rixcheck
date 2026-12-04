# Trimmed sessioninfo::session_info() output. Rows cover problem flags,
# names that start with a flag letter, an unattached package and, as with
# include_base = TRUE, starred base packages.
sessioninfo_lines <- c(
  "- Session info ---------------------------------------------------",
  " setting  value",
  " version  R version 4.3.1 (2023-06-16)",
  " os       Ubuntu 22.04.2 LTS",
  " date     2023-07-01",
  "",
  "- Packages -------------------------------------------------------",
  " ! package    * version date (UTC) lib source",
  "   base       * 4.3.1   2023-06-16 [2] local",
  "   cli          3.6.1   2023-03-23 [1] CRAN (R 4.3.0)",
  "   data.table * 1.14.8  2023-02-17 [1] CRAN (R 4.3.0)",
  "   dplyr      * 1.1.2   2023-04-20 [1] CRAN (R 4.3.0)",
  "   methods    * 4.3.1   2023-06-16 [2] local",
  "   R6         * 2.5.1   2021-08-19 [1] CRAN (R 4.3.0)",
  " VP Rcpp       * 1.0.11  2023-07-06 [1] CRAN (R 4.3.1)",
  " P renv       * 1.0.0   2023-07-07 [1] CRAN (R 4.3.1)",
  "   stats      * 4.3.1   2023-06-16 [2] local",
  "   V8         * 4.3.3   2023-07-18 [1] CRAN (R 4.3.1)",
  "   VGAM         1.1-8   2023-03-09 [1] CRAN (R 4.3.0)",
  "",
  " [1] /home/user/R/library",
  " [2] /usr/lib/R/library"
)

base_lines <- c(
  "R version 4.3.1 (2023-06-16)",
  "Platform: x86_64-pc-linux-gnu (64-bit)",
  "Running under: Ubuntu 22.04.2 LTS",
  "",
  "attached base packages:",
  "[1] stats     graphics  grDevices utils     datasets  methods   base",
  "",
  "other attached packages:",
  "[1] data.table_1.14.8 R6_2.5.1          dplyr_1.1.2",
  "",
  "loaded via a namespace (and not attached):",
  "[1] compiler_4.3.1 cli_3.6.1      tools_4.3.1"
)

write_session_info <- function(lines, env = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".txt", .local_envir = env)
  writeLines(lines, path)
  path
}

test_that("parses sessioninfo::session_info() output", {
  info <- parse_session_info(sessioninfo_lines)
  expect_identical(info$r_ver, "4.3.1")
  expect_identical(info$date, "2023-07-01")
  expect_identical(info$attached,
                   sort(c("data.table", "dplyr", "R6", "Rcpp", "renv", "V8")))
})

test_that("starred base packages are dropped", {
  info <- parse_session_info(sessioninfo_lines)
  expect_false(any(c("base", "methods", "stats") %in% info$attached))
})

test_that("parses base sessionInfo() output", {
  info <- parse_session_info(base_lines)
  expect_identical(info$r_ver, "4.3.1")
  expect_null(info$date)
  expect_identical(info$attached, sort(c("data.table", "dplyr", "R6")))
})

test_that("base sessionInfo() without other attached packages gives none", {
  info <- parse_session_info(base_lines[-(8:10)])
  expect_identical(info$attached, character(0))
})

test_that("errors when no R version is present", {
  expect_error(parse_session_info(c("not", "a session info file")),
               "R version")
})

test_that("errors on a missing file", {
  skip_if_not_installed("rix")
  expect_error(sessioninfo2nix(file.path(tempdir(), "nope.txt")),
               "No session info file")
})

test_that("snaps to the latest snapshot on or before the capture date", {
  skip_if_not_installed("rix")
  avail <- as.Date(rix::available_dates())
  snapped <- as.Date(snap_to_available_date("2023-07-01"))

  expect_true(snapped %in% avail)
  expect_lte(snapped, as.Date("2023-07-01"))
  expect_false(any(avail > snapped & avail <= as.Date("2023-07-01")))

  # a date that is itself a snapshot is kept
  expect_identical(snap_to_available_date(as.character(snapped)),
                   as.character(snapped))
})

test_that("errors on capture dates it cannot snap", {
  skip_if_not_installed("rix")
  expect_error(snap_to_available_date("2010-01-01"), "predates")
  expect_error(snap_to_available_date("2023-02-30"))
})

test_that("builds a date-pinned call from session_info() output", {
  skip_if_not_installed("rix")
  path <- write_session_info(sessioninfo_lines)
  expect_message(
    call <- sessioninfo2nix(path, project_path = "proj",
                            return_rix_call = TRUE),
    "Pinning to rstats-on-nix snapshot")

  expect_identical(call[[1]], quote(rix::rix))
  args <- as.list(call)[-1]
  expect_identical(args$r_pkgs,
                   sort(c("data.table", "dplyr", "R6", "Rcpp", "renv", "V8")))
  expect_identical(args$project_path, "proj")
  expect_identical(args$date, snap_to_available_date("2023-07-01"))
  expect_null(args$r_ver)
})

test_that("builds an R-version-pinned call from base sessionInfo() output", {
  skip_if_not_installed("rix")
  path <- write_session_info(base_lines)
  expect_message(
    call <- sessioninfo2nix(path, return_rix_call = TRUE),
    "pinning R version 4.3.1 only")

  args <- as.list(call)[-1]
  expect_identical(args$r_ver, "4.3.1")
  expect_null(args$date)
})

test_that("... is passed on to rix::rix() and can override", {
  skip_if_not_installed("rix")
  path <- write_session_info(base_lines)
  call <- suppressMessages(sessioninfo2nix(
    path, return_rix_call = TRUE, ide = "rstudio", r_ver = "4.3.2"))

  args <- as.list(call)[-1]
  expect_identical(args$ide, "rstudio")
  expect_identical(args$r_ver, "4.3.2")
})

test_that("no attached packages warns and passes r_pkgs = NULL", {
  skip_if_not_installed("rix")
  path <- write_session_info(base_lines[-(8:10)])
  expect_warning(
    call <- suppressMessages(sessioninfo2nix(path, return_rix_call = TRUE)),
    "No attached packages")
  expect_null(as.list(call)[-1]$r_pkgs)
})

test_that("writes a default.nix", {
  skip_if_not_installed("rix")
  skip_on_cran()
  local_project(default_nix = FALSE)
  writeLines(sessioninfo_lines, "sessionInfo.txt")

  path <- suppressMessages(expect_invisible(
    sessioninfo2nix(message_type = "quiet")))

  expect_identical(path, file.path(".", "default.nix"))
  expect_true(file.exists(path))
  nix <- readLines(path)
  expect_true(any(grepl(snap_to_available_date("2023-07-01"), nix,
                        fixed = TRUE)))
  expect_true(any(grepl("dplyr", nix, fixed = TRUE)))
})

test_that("a date passed in ... replaces the derived pin", {
  skip_if_not_installed("rix")
  path <- write_session_info(base_lines)
  expect_message(
    call <- sessioninfo2nix(path, return_rix_call = TRUE, date = "2024-06-14"),
    "passed in ...", fixed = TRUE)

  args <- as.list(call)[-1]
  expect_identical(args$date, "2024-06-14")
  expect_null(args$r_ver)
})

test_that("an R version passed in ... replaces a derived date", {
  skip_if_not_installed("rix")
  path <- write_session_info(sessioninfo_lines)
  call <- suppressMessages(sessioninfo2nix(path, return_rix_call = TRUE,
                                           r_ver = "4.3.1"))
  args <- as.list(call)[-1]
  expect_identical(args$r_ver, "4.3.1")
  expect_null(args$date)
})

test_that("reports when the snapshot ships a different R version", {
  skip_if_not_installed("rix")
  snapshot_r <- r_version_at(snap_to_available_date("2023-07-01"))
  skip_if(identical(snapshot_r, "4.3.1"), "snapshot matches the session")
  path <- write_session_info(sessioninfo_lines)
  expect_message(sessioninfo2nix(path, return_rix_call = TRUE),
                 paste0("ships R ", snapshot_r), fixed = TRUE)
})

git_lines <- c(
  " setting  value",
  " version  R version 4.4.3 (2025-02-28)",
  " date     2025-03-20",
  "",
  "- Packages -------------------------------------------------------",
  " package * version date (UTC) lib source",
  " dplyr   * 1.1.4   2023-11-17 [1] CRAN (R 4.4.0)",
  " housing * 0.1.0   2025-03-01 [1] Github (rap4all/housing@1c86095)",
  " newfmt  * 0.1.0   2025-03-01 [1] github (Some.User/my-repo@abcdef1234567890abcdef1234567890abcdef12)",
  " glpkg   * 0.2     2025-03-01 [1] gitlab (grp/proj@0123abc)",
  " loaded    0.2     2025-03-01 [1] Github (a/b@0123abc)"
)

test_that("packages installed from GitHub or GitLab are parsed as git sources", {
  info <- parse_session_info(git_lines)

  expect_identical(info$attached, "dplyr")
  expect_named(info$git, c("housing", "newfmt", "glpkg"))
  expect_identical(
    info$git$housing,
    list(package_name = "housing",
         repo_url = "https://github.com/rap4all/housing",
         commit = "1c86095"))
  expect_identical(info$git$newfmt$repo_url,
                   "https://github.com/Some.User/my-repo")
  expect_identical(info$git$newfmt$commit,
                   "abcdef1234567890abcdef1234567890abcdef12")
  expect_identical(info$git$glpkg$repo_url, "https://gitlab.com/grp/proj")
})

test_that("files without git sources give an empty git list", {
  expect_length(parse_session_info(sessioninfo_lines)$git, 0)
  expect_length(parse_session_info(base_lines)$git, 0)
})

test_that("git sources go to git_pkgs and stay out of r_pkgs", {
  skip_if_not_installed("rix")
  path <- write_session_info(git_lines)
  expect_message(
    call <- sessioninfo2nix(path, return_rix_call = TRUE),
    "Git repositories: housing, newfmt, glpkg", fixed = TRUE)

  args <- as.list(call)[-1]
  expect_identical(args$r_pkgs, "dplyr")
  expect_length(args$git_pkgs, 3)
  expect_null(names(args$git_pkgs))
  expect_identical(args$git_pkgs[[1]]$package_name, "housing")
})

test_that("a file with only git packages does not warn about no packages", {
  skip_if_not_installed("rix")
  path <- write_session_info(git_lines[-7])
  expect_no_warning(
    call <- suppressMessages(sessioninfo2nix(path, return_rix_call = TRUE)))
  args <- as.list(call)[-1]
  expect_null(args$r_pkgs)
  expect_length(args$git_pkgs, 3)
})

test_that("git_pkgs passed in ... replaces the derived ones whole", {
  skip_if_not_installed("rix")
  path <- write_session_info(git_lines)
  mine <- list(package_name = "x", repo_url = "https://github.com/u/x",
               commit = "abc1234")
  call <- suppressMessages(sessioninfo2nix(path, return_rix_call = TRUE,
                                           git_pkgs = mine))
  expect_identical(as.list(call)[-1]$git_pkgs, mine)
})
