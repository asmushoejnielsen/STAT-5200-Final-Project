# Step 4. Build a doctor-by-year panel for each of the three diabetes drugs.
#
# Doctors: everyone in the 2013 Part D Prescribers by Provider file in primary care or
#   endocrinology who still prescribes in Part D in 2023.
# Outcome: Part D claims for the drug (a missing row means 0 or fewer than 11, which CMS hides).
# Treatment: first year with a food payment (g_food) or a speaking/consulting payment (g_comp)
#   naming the drug, from Open Payments.
# Output: data/processed/panel/<drug>.rds, one row per doctor-year.
#
# Run: open the project in RStudio, then Source this file.

source(here::here("code/00_setup.R"))
dir.create(PANEL_DIR, showWarnings = FALSE, recursive = TRUE)

DRUG_FILES <- tribble(
  ~drug,           ~partd_file,                 ~launch,
  "empagliflozin", "empagliflozin",             2014L,
  "dapagliflozin", "dapagliflozin-propanediol", 2014L,
  "semaglutide",   "semaglutide",               2018L)  # launch = first year with Part D claims
LAST_YEAR <- 2023L
SPECIALTIES <- c("Family Practice", "Family Medicine", "General Practice",
                 "Internal Medicine", "Geriatric Medicine", "Endocrinology")

# ---- doctors
prescribers_2013 <- readRDS(file.path(RAW_DIR, "partd/2013/_all-prescribers.rds")) |> as_tibble()
prescribers_2023 <- readRDS(file.path(RAW_DIR, "partd/2023/_all-prescribers.rds")) |> as_tibble()
doctors <- prescribers_2013 |>
  distinct(Prscrbr_NPI, .keep_all = TRUE) |>
  filter(Prscrbr_Type %in% SPECIALTIES, Prscrbr_NPI %in% prescribers_2023$Prscrbr_NPI) |>
  transmute(npi = as.character(Prscrbr_NPI), state = Prscrbr_State_Abrvtn, spec = Prscrbr_Type,
            base_clms = as.numeric(Tot_Clms))
stopifnot(!anyDuplicated(doctors$npi))
cat("Doctors:", nrow(doctors), "\n")

# ---- Open Payments, one row per doctor x molecule x year x payment type
payments <- read_csv(file.path(PROCESSED_DIR, "payments_by_drug.csv.gz"),
                     col_types = cols(npi = col_character()), progress = FALSE) |>
  mutate(year = as.integer(year)) |>
  filter(npi %in% doctors$npi)

for (i in seq_len(nrow(DRUG_FILES))) {
  drug_i <- DRUG_FILES$drug[i]
  launch <- DRUG_FILES$launch[i]
  years <- launch:LAST_YEAR

  # claims per doctor-year
  claims <- map(years, \(y) {
    readRDS(file.path(RAW_DIR, "partd", y, str_c(DRUG_FILES$partd_file[i], ".rds"))) |>
      as_tibble() |>
      group_by(npi = as.character(Prscrbr_NPI)) |>
      summarise(claims = sum(as.numeric(Tot_Clms), na.rm = TRUE), .groups = "drop") |>
      mutate(year = y)
  }) |>
    bind_rows()

  # first payment year by type, and yearly food spending
  pay <- payments |> filter(molecule == drug_i)
  first_paid <- pay |>
    group_by(npi) |>
    summarise(g_comp = if (any(type == "comp")) min(year[type == "comp"]) else NA_integer_,
              g_food = if (any(type == "food")) min(year[type == "food"]) else NA_integer_,
              .groups = "drop")
  yearly_usd <- pay |>
    filter(year %in% years) |>
    group_by(npi, year) |>
    summarise(usd_food = sum(usd[type == "food"]), .groups = "drop")

  panel <- expand_grid(npi = sort(doctors$npi), year = years) |>
    left_join(claims, by = c("npi", "year")) |>
    mutate(claims = replace_na(claims, 0)) |>
    inner_join(doctors, by = "npi") |>
    left_join(first_paid, by = "npi") |>
    left_join(yearly_usd, by = c("npi", "year")) |>
    mutate(usd_food = replace_na(usd_food, 0),
           drug = drug_i, launch = launch,
           id = as.integer(factor(npi))) |>
    arrange(npi, year)

  saveRDS(panel, file.path(PANEL_DIR, str_c(drug_i, ".rds")))
  cat(sprintf("%-14s years %d-%d, %s doctor-years\n", drug_i, launch, LAST_YEAR,
              format(nrow(panel), big.mark = ",")))
}
