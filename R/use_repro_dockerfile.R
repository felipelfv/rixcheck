#' Add a Dockerfile that runs the project through its Nix environment
#'
#' Writes a Dockerfile that installs Nix inside a container, builds the
#' project's pinned environment from its committed `default.nix`, and runs
#' the given command through `nix-shell`. The container is a convenience
#' wrapper for users without Nix; the environment itself is still defined
#' entirely by `default.nix`, so the Docker layer adds portability without
#' adding a second, competing environment description.
#'
#' @param run Single shell command executed inside `nix-shell` when the
#'   container starts, e.g. `"quarto render Manuscript/article.qmd"`.
#'
#' @return Invisibly, the path to the written Dockerfile.
#' @export
use_repro_dockerfile <- function(run) {
  stopifnot(is.character(run), length(run) == 1, !is.na(run), nzchar(run))
  if (!file.exists("default.nix")) {
    stop("No default.nix found in the current directory.\n",
         "Generate one first, e.g. with rix::rix(date = ..., r_pkgs = ...).",
         call. = FALSE)
  }
  template <- readLines(
    system.file("templates", "Dockerfile", package = "rixcheck"),
    warn = FALSE)
  txt <- paste(template, collapse = "\n")
  # exec-form CMD: the command is one JSON string handed straight to
  # nix-shell, so quotes, "$" and newlines in it need no extra shell quoting
  txt <- sub("{{RUN}}", json_string(run), txt, fixed = TRUE)
  writeLines(txt, "Dockerfile")
  message("Wrote Dockerfile")
  invisible("Dockerfile")
}

# Encode a string as a JSON string literal, quotes included.
json_string <- function(x) {
  x <- gsub("\\", "\\\\", x, fixed = TRUE)
  x <- gsub("\"", "\\\"", x, fixed = TRUE)
  x <- gsub("\n", "\\n", x, fixed = TRUE)
  x <- gsub("\r", "\\r", x, fixed = TRUE)
  x <- gsub("\t", "\\t", x, fixed = TRUE)
  paste0("\"", x, "\"")
}
