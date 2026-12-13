# Do Sponsored Meals Change Prescribing?

Replication package for my STAT 5200 final project. The paper estimates how a doctor's first
year of company-paid meals for a diabetes drug (Jardiance, Farxiga or Ozempic) changes their
Medicare Part D claims for that drug, using the Callaway and Sant'Anna (2021)
difference-in-differences estimator, and how much the answer depends on how we deal with
companies choosing which doctors to feed.

The paper is `paper/STAT_5200_Final_Project.pdf`. All the tables and figures in it are produced by the code and saved in `results/`.

## How to run

You need R (4.5 or newer), Python 3 and an internet connection. Install the R packages once:

```r
install.packages(c("tidyverse", "here", "broom", "sandwich", "lmtest", "did", "jsonlite"))
```

Then open `STAT 5200 Project.Rproj` in RStudio and run the scripts in `code/` in order, 01 to 08:

- the R scripts: open them and click **Source**
- the two Python scripts (02 and 03): run them from the project folder in a terminal (for example
  RStudio's Terminal tab):
  ```bash
  python3 code/02_download_open_payments.py
  python3 code/03_build_payments.py
  ```

Scripts 01 and 02 download the data. This takes about 1-2 hours the first time because the
Open Payments files are large. If a download stops, run the script again: files that are
already downloaded are skipped. Scripts 03-08 take about 10 minutes together, and the tables
and figures end up in `results/`.

## What each script does

| Script | What it does | Output |
|---|---|---|
| `code/01_download_partd.R` | downloads the Medicare Part D files for the three drugs (2013-2023) and the list of all prescribers in 2013 and 2023 | `data/raw/partd/` |
| `code/02_download_open_payments.py` | downloads the Open Payments general payments (2013-2024) and keeps only payments that name the drugs, plus each doctor's total payments | `data/raw/open-payments/` |
| `code/03_build_payments.py` | sums the payments by doctor, year, drug and type (meals or speaking/consulting) | `data/processed/payments_*.csv.gz` |
| `code/04_build_panel.R` | builds a doctor-by-year panel for each drug: claims, first meal year, first speaking/consulting year | `data/processed/panel/` |
| `code/05_who_gets_fed.R` | descriptive statistics and a logistic regression of who gets fed | `results/estimates/descriptives.csv`, `logit.csv` |
| `code/06_meal_effects.R` | the four Callaway-Sant'Anna models (M1-M4) and M4 by first-year meal spending, for each drug | `results/estimates/<drug>_summary.csv`, `<drug>_es.csv` |
| `code/07_figures.R` | Figures 1 and 2 | `results/figures/` |
| `code/08_tables.R` | Tables 1-5 | `results/tables/` |
| `code/00_setup.R` | packages, paths, sample rules, covariates and the shared functions (loaded by scripts 04-08, you don't run it yourself) | |
| `code/remote_zip.py` | helper for step 2: reads a ZIP file over the internet without downloading all of it | |

## Results

| Paper | File |
|---|---|
| Table 1 (sample) | `results/tables/table1_sample.csv` |
| Table 2 (fed vs. never-fed doctors) | `results/tables/table2_descriptives.csv` |
| Table 3 (logistic regression) | `results/tables/table3_logit.csv` |
| Table 4 (the four models) | `results/tables/table4_models.csv` |
| Table 5 (by meal spending) | `results/tables/table5_spending.csv` |
| Figure 1 | `results/figures/event_study_models.png` |
| Figure 2 | `results/figures/event_study_spending.png` |

## Data

All the data are public and are downloaded by the scripts, so the `data/` folder is not part
of the repository.

- **Medicare Part D Prescribers by Provider and Drug**, 2013-2023 (CMS):
  <https://data.cms.gov/provider-summary-by-type-of-service/medicare-part-d-prescribers>.
  Claims per doctor per drug per year. CMS hides counts under 11, so a missing row is
  treated as 0.
- **Medicare Part D Prescribers by Provider**, 2013 and 2023 (CMS, same page). Used to pick
  the doctors: primary care and endocrinology prescribers in 2013 who still prescribe in 2023.
- **Open Payments general payments**, 2013-2024 (CMS): <https://openpaymentsdata.cms.gov/>.
  Payments from drug companies to doctors. The 2013-2015 files have no NPI, so doctors are
  matched through the Open Payments profile file.

The download scripts use the versions of the files that were current in November 2026. CMS
sometimes republishes old years with corrections, so if a file name in
`code/02_download_open_payments.py` stops working, use the newest file for that year from
<https://download.cms.gov/openpayments/> (the numbers may then change slightly).

The bootstrap uses a fixed seed (5200), so rerunning gives the same numbers.
