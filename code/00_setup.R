# Setup that scripts 04-08 load at the top: packages, folders, settings, and the
# functions they share. You don't run this file yourself.
#
#   food_sample()      the analysis sample for one drug
#   add_covariates()   the doctor characteristics used as covariates
#   run_cs()           the Callaway & Sant'Anna estimator
#   plot_event_study() the event-study figure

suppressPackageStartupMessages({
  library(tidyverse)
  library(here)
  library(broom)
  library(sandwich)
  library(lmtest)
})

# ---- folders (relative to the project folder)
RAW_DIR       <- here("data", "raw")
PROCESSED_DIR <- here("data", "processed")
PANEL_DIR     <- here("data", "processed", "panel")
RESULTS_DIR   <- here("results")

# ---- settings
SEED   <- 5200   # so the bootstrap gives the same numbers every time
BITERS <- 999    # bootstrap draws

DRUGS <- c("empagliflozin", "dapagliflozin", "semaglutide")
BRAND <- c(empagliflozin = "Jardiance", dapagliflozin = "Farxiga", semaglutide = "Ozempic")

# first-year meal spending groups
MEAL_BREAKS <- c(0, 20, 100, Inf)
MEAL_BINS   <- c("< $20", "$20-100", "> $100")
MEAL_LABEL  <- c("< $20" = "Under $20", "$20-100" = "$20 to under $100", "> $100" = "$100 or more")

# covariates in the doubly robust models and the logistic regression (all measured
# in 2013 or in the drug's launch year, before any doctor in the sample is fed)
COVARIATES <- c("l_base",   # log Part D claims, 2013
                "l_met",    # log metformin claims, 2013
                "l_dia",    # log payments for diabetes drugs up to launch
                "l_gen13",  # log industry payments of any kind, 2013
                "l_genL",   # log industry payments of any kind, launch year
                "endo",     # endocrinologist
                "im",       # internal medicine (reference: other primary care)
                "r_ne", "r_mw", "r_s")   # region (reference: West)

COLOURS <- c("#257de0", "#f47230", "#00b894", "#7b5ea7")


# ============================================================ the sample

# One drug's panel, keeping only:
#  - doctors who never got speaking or consulting fees for the drug
#  - doctors not fed before launch + 2 (so every fed doctor has two years before the meal)
# and adding:
#  - G: first meal year, or 0 if not fed by 2023 (the last year of claims)
#  - later2024: first fed in 2024
#  - bin: how much was spent on meals in the first meal year
food_sample <- function(drug) {
  p <- readRDS(file.path(PANEL_DIR, str_c(drug, ".rds"))) |> as_tibble() |> arrange(id, year)
  last_year <- max(p$year)

  p <- p |>
    filter(is.na(g_comp)) |>
    filter(is.na(g_food) | g_food >= launch + 2) |>
    mutate(G = if_else(is.na(g_food) | g_food > last_year, 0L, as.integer(g_food)),
           later2024 = !is.na(g_food) & g_food > last_year)

  first_meal <- p |>
    filter(G > 0, year == G) |>
    transmute(id, first_usd = usd_food,
              bin = cut(first_usd, MEAL_BREAKS, labels = MEAL_BINS, right = FALSE))
  left_join(p, first_meal, by = "id")
}


# ============================================================ covariates

DIABETES_DRUGS <- c("albiglutide", "canagliflozin", "dapagliflozin", "dulaglutide", "empagliflozin",
                    "ertugliflozin", "exenatide", "liraglutide", "lixisenatide", "semaglutide",
                    "tirzepatide")
NORTHEAST <- c("CT", "ME", "MA", "NH", "RI", "VT", "NJ", "NY", "PA")
MIDWEST   <- c("IL", "IN", "MI", "OH", "WI", "IA", "KS", "MN", "MO", "NE", "ND", "SD")
SOUTH     <- c("DE", "DC", "FL", "GA", "MD", "NC", "SC", "VA", "WV", "AL", "KY", "MS", "TN",
               "AR", "LA", "OK", "TX")

# Adds the covariates to a table with one row per doctor (columns npi, spec, state, base_clms).
# L is the drug's launch year.
add_covariates <- function(d, L) {
  payments <- read_csv(file.path(PROCESSED_DIR, "payments_by_drug.csv.gz"),
                       col_types = cols(npi = col_character()), progress = FALSE)
  all_payments <- read_csv(file.path(PROCESSED_DIR, "payments_total.csv.gz"),
                           col_types = cols(npi = col_character()), progress = FALSE)

  metformin <- readRDS(file.path(RAW_DIR, "partd/2013/metformin-hcl.rds")) |>
    as_tibble() |>
    group_by(npi = as.character(Prscrbr_NPI)) |>
    summarise(met13 = sum(as.numeric(Tot_Clms)), .groups = "drop")
  diabetes_pay <- payments |>
    filter(molecule %in% DIABETES_DRUGS, year <= L) |>
    group_by(npi) |>
    summarise(dia_usd_L = sum(usd), .groups = "drop")
  gen13 <- all_payments |> filter(year == 2013) |> select(npi, gen13 = usd)
  genL  <- all_payments |> filter(year == L) |> select(npi, genL = usd)

  d |>
    left_join(metformin, by = "npi") |>
    left_join(diabetes_pay, by = "npi") |>
    left_join(gen13, by = "npi") |>
    left_join(genL, by = "npi") |>
    mutate(across(c(met13, dia_usd_L, gen13, genL), \(x) replace_na(x, 0)),
           l_base  = log1p(base_clms),
           l_met   = log1p(met13),
           l_dia   = log1p(dia_usd_L),
           l_gen13 = log1p(gen13),
           l_genL  = log1p(genL),
           endo = as.integer(spec == "Endocrinology"),
           im   = as.integer(spec == "Internal Medicine"),
           r_ne = as.integer(state %in% NORTHEAST),
           r_mw = as.integer(state %in% MIDWEST),
           r_s  = as.integer(state %in% SOUTH))
}


# ============================================================ the estimator

# Callaway & Sant'Anna with not-yet-treated controls, the year before the first meal as the
# base year, and bootstrap standard errors clustered by doctor. Without covariates it is the
# plain estimator; with covariates it is doubly robust.
# Returns the event study (years -4 to 4) and a one-row summary: the overall average effect,
# the p-value of the pre-trend test, and how many cohort-year effects could not be estimated.
run_cs <- function(dat, covariates = NULL) {
  set.seed(SEED)
  fit <- did::att_gt(yname = "claims", tname = "year", idname = "id", gname = "G",
                     xformla = if (is.null(covariates)) NULL else reformulate(covariates),
                     est_method = if (is.null(covariates)) "reg" else "dr",
                     data = as.data.frame(dat), control_group = "notyettreated",
                     base_period = "universal", bstrap = TRUE, biters = BITERS,
                     clustervars = "id")
  event_study <- did::aggte(fit, type = "dynamic", min_e = -4, max_e = 4, na.rm = TRUE)
  overall <- did::aggte(fit, type = "simple", na.rm = TRUE)

  list(es = tibble(e = event_study$egt, att = event_study$att.egt, se = event_study$se.egt),
       summary = tibble(n_fed = n_distinct(dat$id[dat$G > 0]),
                        att = overall$overall.att,
                        se = overall$overall.se,
                        pre_p = if (is.null(fit$Wpval)) NA_real_ else as.numeric(fit$Wpval),
                        na_cells = sum(is.na(fit$att)),
                        cells = length(fit$att)))
}


# ============================================================ the figure

# Event-study plot: one panel per drug (same vertical axis in every panel), the groups
# shifted a little sideways so they don't overlap, and 95% confidence intervals.
plot_event_study <- function(dat, group, colours, x_label, legend_rows = 1) {
  n <- n_distinct(dat[[group]])
  dat <- dat |>
    mutate(group = factor(.data[[group]]),
           x = e + (as.integer(group) - (n + 1) / 2) * 0.15,
           se = replace_na(se, 0))
  ggplot(dat, aes(x, att, colour = group, shape = group)) +
    geom_hline(yintercept = 0, colour = "grey60", linewidth = 0.4) +
    geom_vline(xintercept = -0.5, colour = "grey60", linewidth = 0.4, linetype = "dashed") +
    geom_linerange(aes(ymin = att - 1.96 * se, ymax = att + 1.96 * se), linewidth = 0.5) +
    geom_line(linewidth = 0.6) +
    geom_point(size = 2.2) +
    facet_wrap(~drug, nrow = 1) +
    scale_x_continuous(breaks = -4:4) +
    scale_colour_manual(values = colours, name = NULL) +
    scale_shape_manual(values = c(16, 17, 15, 18)[seq_len(n)], name = NULL) +
    guides(colour = guide_legend(nrow = legend_rows), shape = guide_legend(nrow = legend_rows)) +
    labs(x = x_label, y = "Effect on Part D claims per year") +
    theme_minimal(base_size = 11) +
    theme(legend.position = "top", panel.grid.minor = element_blank(),
          panel.grid.major.x = element_blank())
}
