# Step 1. Download the Medicare Part D data from the data.cms.gov API.
#
#   Prescribers by Provider and Drug, 2013-2023: the rows for the three study drugs
#   (and metformin in 2013, used as a covariate)
#     -> data/raw/partd/<year>/<drug>.rds
#   Prescribers by Provider, 2013 and 2023: one row per prescriber (all drugs combined),
#   used to define the doctors in the study
#     -> data/raw/partd/<year>/_all-prescribers.rds
#
# Files that are already downloaded are skipped, so the script can be restarted.
# Takes roughly 30-60 minutes, depending on the connection.
#
# Run: open the project in RStudio, then Source this file.

library(jsonlite)

API <- "https://data.cms.gov/data-api/v1/dataset/"
OUT <- here::here("data", "raw", "partd")

# dataset ids on data.cms.gov, one per year
DRUG_IDS <- c(
  "2013" = "c6905d43-45de-470d-897c-9ed8e75e256d", "2014" = "0779bc8d-18dd-40b8-9d61-7addc8b0daf1",
  "2015" = "1d650894-8afe-4056-ba31-a85cb0e3cee6", "2016" = "25106f9d-0eb8-4ba7-b237-486ee87d910a",
  "2017" = "05f108dd-76c4-49f4-9fdc-788d8f4251ec", "2018" = "802fe556-311f-4962-8d75-d5f4ff405884",
  "2019" = "2a6705e6-7a1e-460c-ba22-35249a531918", "2020" = "7795fe20-e80e-435a-a9ed-d2d65e05feeb",
  "2021" = "f68114ed-f854-4ffc-9c6e-ed78b5e2f8d0", "2022" = "b101b457-ffa4-49bb-8fd9-27c1266086e2",
  "2023" = "e54db557-cd82-4e91-a0fe-61aad5865d69")
PROVIDER_IDS <- c("2013" = "b220b86f-30f6-4196-ab70-72fc209aae94",
                  "2023" = "42888afe-3b85-4a61-a4ee-091f00bd62bc")
PROVIDER_COLS <- c("Prscrbr_NPI", "Prscrbr_Type", "Prscrbr_City", "Prscrbr_State_Abrvtn",
                   "Tot_Clms", "Tot_Benes")

# what to download: generic name in the CMS file, file name, years
DOWNLOADS <- list(
  list(generic = "Empagliflozin",             file = "empagliflozin",             years = 2014:2023),
  list(generic = "Dapagliflozin Propanediol", file = "dapagliflozin-propanediol", years = 2014:2023),
  list(generic = "Semaglutide",               file = "semaglutide",               years = 2018:2023),
  list(generic = "Metformin HCl",             file = "metformin-hcl",             years = 2013))

# one API request, retried a few times if it fails
get_json <- function(url, tries = 5) {
  for (i in seq_len(tries)) {
    d <- tryCatch(fromJSON(url), error = function(e) e)
    if (!inherits(d, "error")) return(d)
    message("  request failed, retry ", i)
    Sys.sleep(2^i)
  }
  stop("Could not download ", url)
}

# the API returns at most 5000 rows at a time, so keep asking until a short page comes back
get_all_pages <- function(url, size = 5000) {
  pages <- list()
  offset <- 0
  repeat {
    d <- get_json(paste0(url, "&size=", size, "&offset=", offset))
    if (NROW(d) == 0) break
    pages[[length(pages) + 1]] <- d
    if (NROW(d) < size) break
    offset <- offset + size
  }
  if (length(pages) == 0) data.frame() else do.call(rbind, pages)
}

save_rds <- function(d, f) {
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  saveRDS(d, paste0(f, ".tmp"))
  file.rename(paste0(f, ".tmp"), f)       # so a stopped download never leaves half a file
  cat("Saved", f, "-", NROW(d), "rows\n")
}

# ---- drug files
for (x in DOWNLOADS) for (year in x$years) {
  f <- file.path(OUT, year, paste0(x$file, ".rds"))
  if (file.exists(f)) next
  url <- paste0(API, DRUG_IDS[[as.character(year)]], "/data?filter[Gnrc_Name]=",
                URLencode(x$generic, reserved = TRUE))
  save_rds(get_all_pages(url), f)
}

# ---- all prescribers, 2013 and 2023
for (year in names(PROVIDER_IDS)) {
  f <- file.path(OUT, year, "_all-prescribers.rds")
  if (file.exists(f)) next
  url <- paste0(API, PROVIDER_IDS[[year]], "/data?column=", paste(PROVIDER_COLS, collapse = ","))
  save_rds(get_all_pages(url), f)
}
