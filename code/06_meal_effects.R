# Step 6. Effect of a first meal year on claims, for each drug: Callaway & Sant'Anna in a
# 2 x 2 design (comparison group x covariate adjustment).
#
#                          no covariates    doubly robust
#   never-fed controls          M1               M2
#   fed-later controls          M3               M4   (preferred)
#
# Never-fed controls: doctors never fed, plus fed doctors before their first meal.
# Fed-later controls: only doctors who are eventually fed (by 2024), so each cohort is
# compared with doctors first fed in later years.
# M4 is also run for each first-year meal-spending group.
# Output: results/estimates/<drug>_{summary,es}.csv  (Tables 4 and 5, and both figures)
#
# Run: open the project in RStudio, then Source this file. It runs the three drugs one
# after the other (about 5 minutes).

source(here::here("code/00_setup.R"))
out <- file.path(RESULTS_DIR, "estimates")
dir.create(out, showWarnings = FALSE, recursive = TRUE)

for (drug in DRUGS) {
  # sample, and covariates measured in the launch year L (one row per doctor, joined back on)
  p <- food_sample(drug)
  L <- p$launch[1]
  d <- p |>
    filter(year == L) |>
    select(id, npi, spec, state, base_clms) |>
    add_covariates(L)
  p <- inner_join(p, select(d, id, all_of(COVARIATES)), by = "id")

  never_fed <- p                                 # everyone
  fed_later <- filter(p, G > 0 | later2024)      # only doctors fed by 2024

  # the four models (names are "model|spending group")
  fits <- list()
  fits[["M1|All sizes"]] <- run_cs(never_fed)
  fits[["M2|All sizes"]] <- run_cs(never_fed, COVARIATES)
  fits[["M3|All sizes"]] <- run_cs(fed_later)
  fits[["M4|All sizes"]] <- run_cs(fed_later, COVARIATES)

  # M4 for each first-year spending group: that group's fed doctors, compared with the
  # not-yet-fed doctors in the same group and the doctors first fed in 2024
  for (b in MEAL_BINS) {
    fits[[str_c("M4|", b)]] <- run_cs(filter(fed_later, G == 0 | bin == b), COVARIATES)
  }

  # save: one row per model (summary), and one row per model and event year (es)
  summary <- map(fits, "summary") |>
    bind_rows(.id = "name") |>
    separate_wider_delim(name, "|", names = c("model", "bin")) |>
    mutate(drug = drug, .before = 1)
  es <- map(fits, "es") |>
    bind_rows(.id = "name") |>
    separate_wider_delim(name, "|", names = c("model", "bin")) |>
    mutate(drug = drug, .before = 1)
  write_csv(summary, file.path(out, str_c(drug, "_summary.csv")), na = "")
  write_csv(es, file.path(out, str_c(drug, "_es.csv")), na = "")
}
