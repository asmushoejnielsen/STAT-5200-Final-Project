# Step 7. The two event-study figures of the paper, from the saved estimates.
#   results/figures/event_study_models.png    Figure 1: all meal sizes, the four models M1-M4
#   results/figures/event_study_spending.png  Figure 2: preferred model M4 by first-year meal spending
#
# Run: open the project in RStudio, then Source this file.

source(here::here("code/00_setup.R"))
dir.create(file.path(RESULTS_DIR, "figures"), showWarnings = FALSE, recursive = TRUE)

es <- map(DRUGS, \(d) read_csv(file.path(RESULTS_DIR, "estimates", str_c(d, "_es.csv")), show_col_types = FALSE)) |>
  bind_rows() |>
  mutate(drug = factor(BRAND[drug], levels = BRAND[DRUGS]))
x_label <- "Years since first meal year (−1 = reference)"

# ---- 1. the four models
MODEL_LABEL <- c(M1 = "M1: never-fed controls, no covariates",
                 M2 = "M2: never-fed controls, doubly robust",
                 M3 = "M3: fed-later controls, no covariates",
                 M4 = "M4: fed-later controls, doubly robust (preferred)")
models <- es |>
  filter(bin == "All sizes") |>
  mutate(model = factor(MODEL_LABEL[model], levels = MODEL_LABEL))
ggsave(file.path(RESULTS_DIR, "figures", "event_study_models.png"),
       plot_event_study(models, "model", COLOURS, x_label, legend_rows = 2),
       width = 9, height = 4.4, dpi = 200, bg = "white")

# ---- 2. preferred model by first-year meal spending
spending <- es |>
  filter(model == "M4", bin %in% MEAL_BINS) |>
  mutate(bin = factor(MEAL_LABEL[bin], levels = MEAL_LABEL))
ggsave(file.path(RESULTS_DIR, "figures", "event_study_spending.png"),
       plot_event_study(spending, "bin", COLOURS[1:3], x_label),
       width = 9, height = 4, dpi = 200, bg = "white")
