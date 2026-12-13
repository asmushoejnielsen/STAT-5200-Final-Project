# Step 8. The five tables of the paper, from the saved estimates, as CSV files:
#   results/tables/table1_sample.csv        Table 1: sample construction
#   results/tables/table2_descriptives.csv  Table 2: fed vs never-fed doctors
#   results/tables/table3_logit.csv         Table 3: logistic regression (odds ratios)
#   results/tables/table4_models.csv        Table 4: the four models
#   results/tables/table5_spending.csv      Table 5: M4 by first-year meal spending
#
# Run: open the project in RStudio, then Source this file.

source(here::here("code/00_setup.R"))
est <- file.path(RESULTS_DIR, "estimates")
out <- file.path(RESULTS_DIR, "tables")
dir.create(out, showWarnings = FALSE, recursive = TRUE)

# helpers for formatting numbers the way the paper shows them
two  <- \(x) sprintf("%.2f", x)
pval <- \(p) if_else(round(p, 3) == 0, "< 0.001", sprintf("%.3f", p))

# row names as in the paper
LABEL <- c(n = "Physicians", base_clms = "Part D claims, all drugs, 2013", met13 = "Metformin claims, 2013",
           any_dia = "Any diabetes drug payment up to launch", any_gen13 = "Any industry payment, 2013",
           any_genL = "Any industry payment, launch year", endo = "Endocrinologist", im = "Internal medicine",
           r_s = "South", l_base = "Log Part D claims, 2013", l_met = "Log metformin claims, 2013",
           l_dia = "Log diabetes drug payments up to launch", l_gen13 = "Log industry payments, 2013",
           l_genL = "Log industry payments, launch year", r_ne = "Northeast", r_mw = "Midwest")

# one column per drug, in the paper's order
by_drug <- \(tab) tab |> pivot_wider(names_from = drug, values_from = value) |>
  select(1, all_of(DRUGS)) |> rename_with(\(x) BRAND[x], all_of(DRUGS))


# ============================================================ Table 1: sample

table1 <- map(DRUGS, \(drug) {
  panel  <- readRDS(file.path(PANEL_DIR, str_c(drug, ".rds")))
  sample <- food_sample(drug)
  doctors <- sample |> filter(year == max(year))     # one row per doctor
  fed     <- sample |> filter(G > 0, year == G)      # fed doctors in their first meal year
  before  <- sample |> filter(G > 0, year == G - 1)  # fed doctors the year before
  no_fees <- panel |> filter(is.na(g_comp))

  tibble(drug = drug,
         row = c("First year with Part D claims",
                 "Ever received speaking or consulting fees (excluded)",
                 "First meal before launch + 2 (excluded)",
                 "Physicians in the analysis sample",
                 "  Never treated through 2024",
                 "  First treated in 2024",
                 "  First treated within the study period",
                 "    First-year spending under $20",
                 "    First-year spending $20 to under $100",
                 "    First-year spending $100 or more",
                 "Median first-year meal spending ($)",
                 "Mean claims in the year before treatment"),
         value = c(panel$launch[1],
                   n_distinct(panel$id[!is.na(panel$g_comp)]),
                   n_distinct(no_fees$id[!is.na(no_fees$g_food) & no_fees$g_food < no_fees$launch + 2]),
                   nrow(doctors),
                   sum(doctors$G == 0 & !doctors$later2024),
                   sum(doctors$later2024),
                   nrow(fed),
                   sum(fed$bin == "< $20"),
                   sum(fed$bin == "$20-100"),
                   sum(fed$bin == "> $100"),
                   round(median(fed$usd_food)),
                   round(mean(before$claims), 1)))
}) |> bind_rows()
write_csv(by_drug(table1), file.path(out, "table1_sample.csv"))


# ============================================================ Table 2: fed vs never fed

table2 <- read_csv(file.path(est, "descriptives.csv"), show_col_types = FALSE) |>
  mutate(across(c(any_dia, any_gen13, any_genL, endo, im, r_s), \(x) 100 * x)) |>   # shares in %
  pivot_longer(c(n, base_clms, met13, any_dia, any_gen13, any_genL, endo, im, r_s), names_to = "row") |>
  mutate(value = round(value),
         row = str_c(LABEL[row], if_else(row %in% c("n", "base_clms", "met13"), "", " (%)")),
         column = str_c(BRAND[drug], ": ", if_else(group == "fed", "Treated", "Never treated"))) |>
  select(row, column, value) |>
  pivot_wider(names_from = column, values_from = value) |>
  select(row, all_of(str_c(rep(BRAND[DRUGS], each = 2), ": ", rep(c("Never treated", "Treated"), 3))))
write_csv(table2, file.path(out, "table2_descriptives.csv"))


# ============================================================ Table 3: logistic regression

table3 <- read_csv(file.path(est, "logit.csv"), show_col_types = FALSE) |>
  filter(term != "(Intercept)") |>
  mutate(odds_ratio = exp(estimate),
         se = odds_ratio * std.error,                    # delta method
         value = str_c(two(odds_ratio), " (", two(se), ")")) |>
  select(row = term, drug, value) |>
  mutate(row = LABEL[row])
physicians <- read_csv(file.path(est, "logit.csv"), show_col_types = FALSE) |>
  distinct(drug, n) |>
  transmute(row = "Physicians", drug, value = as.character(n))
write_csv(by_drug(bind_rows(table3, physicians)), file.path(out, "table3_logit.csv"))


# ============================================================ Tables 4 and 5: effects

summary <- map(DRUGS, \(d) read_csv(file.path(est, str_c(d, "_summary.csv")), show_col_types = FALSE)) |>
  bind_rows() |>
  mutate(effect = str_c(two(att), " (", two(se), ")", if_else(na_cells > 0, " †", "")))   # † = a cell is missing
es <- map(DRUGS, \(d) read_csv(file.path(est, str_c(d, "_es.csv")), show_col_types = FALSE)) |>
  bind_rows()

all_sizes <- summary |> filter(bin == "All sizes")

# largest pre-meal event-study estimate in absolute value (years -4 to -2)
largest_pre <- es |>
  filter(bin == "All sizes", e %in% -4:-2) |>
  group_by(drug, model) |>
  summarise(value = sprintf("%.1f", max(abs(att))), .groups = "drop")

# M4 as a percent of M1
m4_of_m1 <- all_sizes |>
  group_by(drug) |>
  summarise(value = sprintf("%.0f", 100 * att[model == "M4"] / att[model == "M1"]))

table4 <- bind_rows(
  all_sizes |> transmute(row = str_c(model, ": effect (SE)"), drug, value = effect),
  all_sizes |> transmute(row = str_c(model, ": pre-trend test p"), drug, value = pval(pre_p)),
  largest_pre |> transmute(row = str_c(model, ": largest pre-meal estimate"), drug, value),
  m4_of_m1 |> transmute(row = "M4 effect as % of M1", drug, value))
write_csv(by_drug(table4), file.path(out, "table4_models.csv"))

table5 <- summary |>
  filter(model == "M4", bin != "All sizes") |>
  mutate(bin = MEAL_LABEL[bin]) |>
  transmute(bin, drug, `effect (SE)` = effect, `pre-trend test p` = pval(pre_p),
            physicians = as.character(n_fed)) |>
  pivot_longer(c(`effect (SE)`, `pre-trend test p`, physicians), names_to = "stat") |>
  mutate(row = str_c(bin, ": ", stat)) |>
  select(row, drug, value)
write_csv(by_drug(table5), file.path(out, "table5_spending.csv"))
