test_that("errors without a default.nix", {
  local_project(default_nix = FALSE)
  expect_error(use_repro_dockerfile(run = "Rscript analysis.R"), "default.nix")
})

test_that("errors unless run is a single string", {
  local_project()
  expect_error(use_repro_dockerfile(run = c("a", "b")))
  expect_error(use_repro_dockerfile(run = 1))
})

test_that("writes a Dockerfile with the run command substituted", {
  local_project()
  path <- expect_invisible(use_repro_dockerfile(run = "quarto render paper.qmd"))

  expect_identical(path, "Dockerfile")
  expect_true(file.exists("Dockerfile"))

  txt <- readLines("Dockerfile")
  expect_true(any(grepl("nix-build", txt, fixed = TRUE)))
  expect_identical(
    txt[length(txt)],
    'CMD ["nix-shell", "default.nix", "--run", "quarto render paper.qmd"]')
  expect_false(any(grepl("{{", txt, fixed = TRUE)))
})

test_that("quotes, backslashes and newlines survive in the CMD", {
  skip_if_not_installed("yaml")
  local_project()
  run <- "Rscript -e \"cat('a\\\\b', \\\"$HOME\\\")\"\nquarto render p.qmd"
  use_repro_dockerfile(run = run)

  cmd <- sub("^CMD ", "", tail(readLines("Dockerfile"), 1))
  # a JSON array is also valid YAML flow syntax, so yaml can decode it
  expect_identical(yaml::yaml.load(cmd),
                   c("nix-shell", "default.nix", "--run", run))
})

test_that("errors on an empty or missing run command", {
  local_project()
  expect_error(use_repro_dockerfile(run = ""))
  expect_error(use_repro_dockerfile(run = NA_character_))
})
