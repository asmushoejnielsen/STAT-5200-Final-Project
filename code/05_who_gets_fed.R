# Step 5. Which doctors do companies feed? For each drug:
#  - the average characteristics of fed and never-fed doctors (Table 2)
#  - a logistic regression of being fed on the covariates, with robust standard errors (Table 3)
# Fed = first meal year from launch + 2 to 2023; never fed = no meal through 2024.
# Output: results/estimates/descriptives.csv and logit.csv
#
# Run: open the project in RStudio, then Source this file.

source(here::here("code/00_setup.R"))
out <- file.path(RESULTS_DIR, "estimates")
dir.create(out, showWarnings = FALSE, recursive = TRUE)

descriptives <- list()
logit <- list()

for (drug in DRUGS) {
  # one row per doctor, in the launch year L (doctors first fed in 2024 are left out)
  p <- food_sample(drug)
  L <- p$launch[1]
  d <- p |>
    filter(year == L, G > 0 | !later2024) |>
    select(id, npi, G, spec, state, base_clms) |>
    add_covariates(L) |>
    mutate(fed = as.integer(G > 0),
           any_dia = as.integer(dia_usd_L > 0),   # payments shown as "any payment" because a
           any_gen13 = as.integer(gen13 > 0),     # few very large payments dominate the means
           any_genL = as.integer(genL > 0))

  # Table 2: averages for fed and never-fed doctors
  descriptives[[drug]] <- d |>
    mutate(group = if_else(fed == 1, "fed", "never fed")) |>
    group_by(group) |>
    summarise(n = n(),
              across(c(base_clms, met13, any_dia, any_gen13, any_genL, endo, im, r_s), mean)) |>
    mutate(drug = drug)

  # Table 3: logistic regression with heteroskedasticity-robust standard errors
  model <- glm(reformulate(COVARIATES, "fed"), data = d, family = binomial())
  logit[[drug]] <- coeftest(model, vcov = vcovHC(model, type = "HC1")) |>
    tidy() |>
    mutate(drug = drug, n = nrow(d), n_fed = sum(d$fed))
}

write_csv(bind_rows(descriptives), file.path(out, "descriptives.csv"))
write_csv(bind_rows(logit), file.path(out, "logit.csv"))
