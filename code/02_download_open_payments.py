"""
Step 2. Download the CMS Open Payments data (general payments, program years 2013-2024).

The published files are very large (2-15 GB of text per year), so instead of saving them
this script reads each ZIP file over the internet and keeps only what the project needs:

  data/raw/open-payments/gnrl_<year>_brands.csv.gz   payments to doctors that name one of the
                                                     diabetes brands below (plus a few other
                                                     brands that sometimes appear in the same rows)
  data/raw/open-payments/gnrl_<year>_totals.csv.gz   all general payments to each doctor, any product
  data/raw/open-payments/profiles.csv.gz             profile ID -> NPI, needed for 2013-2015,
                                                     whose files have no NPI column

2024 is only used to tell which doctors are first fed in 2024.
Years that are already downloaded are skipped. About 5 minutes per year.

Usage (from the project folder):  python3 code/02_download_open_payments.py
"""
import csv
import gzip
import io
import os
import re
import sys
import zipfile
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from remote_zip import HttpRangeFile

BASE = "https://download.cms.gov/openpayments/"
ZIPS = {  # newest publication of each program year, from openpaymentsdata.cms.gov
    2013: "PGYR13_P012221.ZIP",
    2014: "PGYR14_P012122.ZIP",
    2015: "PGYR15_P012023.ZIP",
    2016: "PGYR16_P011824.ZIP",
    2017: "PGYR2017_P01302025_01212025.zip",
    2018: "PGYR2018_P01232026_01102026.zip",
    2019: "PGYR2019_P06302026_06032026.zip",
    2020: "PGYR2020_P06302026_06032026.zip",
    2021: "PGYR2021_P06302026_06032026.zip",
    2022: "PGYR2022_P06302026_06032026.zip",
    2023: "PGYR2023_P06302026_06032026.zip",
    2024: "PGYR2024_P06302026_06032026.zip",
}
PROFILES_ZIP = "PHPRFL_P01232026_01102026.zip"
OUT = "data/raw/open-payments"

# Brand name -> molecule. The three study drugs and their combination pills, the other
# diabetes drugs in the same classes (used for the "earlier payments for diabetes drugs"
# covariate), and the blood thinners. The blood thinners are not used in the analysis, but
# when one payment row names several brands its amount is split equally between them, so
# they have to be in the list to get the same split.
BRANDS = {
    "ELIQUIS": "apixaban",
    "XARELTO": "rivaroxaban", "PRADAXA": "dabigatran", "SAVAYSA": "edoxaban",
    "FARXIGA": "dapagliflozin", "XIGDUO": "dapagliflozin", "QTERN": "dapagliflozin",
    "JARDIANCE": "empagliflozin", "GLYXAMBI": "empagliflozin", "SYNJARDY": "empagliflozin",
    "TRIJARDY": "empagliflozin",
    "INVOKANA": "canagliflozin", "INVOKAMET": "canagliflozin", "STEGLATRO": "ertugliflozin",
    "TRULICITY": "dulaglutide",
    "OZEMPIC": "semaglutide", "RYBELSUS": "semaglutide", "WEGOVY": "semaglutide",
    "VICTOZA": "liraglutide", "SAXENDA": "liraglutide", "XULTOPHY": "liraglutide",
    "BYETTA": "exenatide", "BYDUREON": "exenatide", "TANZEUM": "albiglutide",
    "ADLYXIN": "lixisenatide", "SOLIQUA": "lixisenatide", "MOUNJARO": "tirzepatide",
}
BRAND_RE = re.compile("|".join(sorted(BRANDS, key=len, reverse=True)))


def open_csv_in_zip(zip_name, key):
    """Open the one CSV in a remote ZIP whose name contains `key`."""
    z = zipfile.ZipFile(HttpRangeFile(BASE + zip_name))
    m = [i for i in z.infolist() if key in i.filename.upper() and i.filename.lower().endswith(".csv")]
    if len(m) != 1:
        raise RuntimeError(f"{zip_name}: expected one {key} csv, found {[i.filename for i in m]}")
    return io.TextIOWrapper(z.open(m[0]), encoding="utf-8", errors="replace", newline="")


def column(header, *names):
    for n in names:
        if n in header:
            return header.index(n)
    return None


def download_year(year):
    rows = csv.reader(open_csv_in_zip(ZIPS[year], "GNRL"))
    h = next(rows)
    i_type = column(h, "Covered_Recipient_Type")
    i_prof = column(h, "Covered_Recipient_Profile_ID", "Physician_Profile_ID")
    i_npi = column(h, "Covered_Recipient_NPI")                       # not there before 2016
    i_amt = column(h, "Total_Amount_of_Payment_USDollars")
    i_n = column(h, "Number_of_Payments_Included_in_Total_Amount")
    i_date = column(h, "Date_of_Payment")
    i_nat = column(h, "Nature_of_Payment_or_Transfer_of_Value")
    i_form = column(h, "Form_of_Payment_or_Transfer_of_Value")
    i_mfr = column(h, "Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name")
    i_rec = column(h, "Record_ID")
    i_drug = [j for j, n in enumerate(h) if re.fullmatch(
        r"Name_of_Associated_Covered_Drug_or_Biological\d|Name_of_Drug_or_Biological_or_Device_or_Medical_Supply_\d", n)]
    assert None not in (i_type, i_prof, i_amt, i_date, i_nat) and i_drug, f"{year}: unexpected columns"

    def get(r, i):
        return r[i] if i is not None else ""

    totals = defaultdict(lambda: [0.0, 0])
    tmp = f"{OUT}/gnrl_{year}_brands.csv.gz.part"
    with gzip.open(tmp, "wt", newline="") as g:
        w = csv.writer(g)
        w.writerow(["program_year", "profile_id", "npi", "date", "amount_usd", "n_payments",
                    "nature", "form", "manufacturer", "brands", "molecules", "record_id"])
        for r in rows:
            if "Physician" not in r[i_type]:
                continue
            key = (r[i_prof], get(r, i_npi))
            try:
                amount = float(r[i_amt] or 0)
            except ValueError:
                amount = 0.0
            t = totals[key]
            t[0] += amount
            t[1] += 1
            hits = sorted(set(BRAND_RE.findall(" | ".join(r[j] for j in i_drug if r[j]).upper())))
            if hits:
                w.writerow([year, r[i_prof], key[1], r[i_date], r[i_amt], get(r, i_n), r[i_nat],
                            get(r, i_form), get(r, i_mfr), "|".join(hits),
                            "|".join(sorted({BRANDS[b] for b in hits})), get(r, i_rec)])
    with gzip.open(f"{OUT}/gnrl_{year}_totals.csv.gz", "wt", newline="") as g:
        w = csv.writer(g)
        w.writerow(["program_year", "profile_id", "npi", "total_usd", "n_records"])
        for (p, npi), (a, n) in totals.items():
            w.writerow([year, p, npi, round(a, 2), n])
    os.replace(tmp, tmp[:-5])   # the brands file appears last, so a finished year has both files


def download_profiles():
    rows = csv.reader(open_csv_in_zip(PROFILES_ZIP, "PRFL"))
    h = next(rows)
    keep = ["Covered_Recipient_Profile_Type", "Covered_Recipient_Profile_ID",
            "Associated_Covered_Recipient_Profile_ID_1", "Associated_Covered_Recipient_Profile_ID_2",
            "Covered_Recipient_NPI", "Covered_Recipient_Profile_State",
            "Covered_Recipient_Profile_Primary_Specialty"]
    idx = [h.index(k) for k in keep]
    tmp = f"{OUT}/profiles.csv.gz.part"
    with gzip.open(tmp, "wt", newline="") as g:
        w = csv.writer(g)
        w.writerow(keep)
        for r in rows:
            w.writerow([r[j] for j in idx])
    os.replace(tmp, tmp[:-5])


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    if not os.path.exists(f"{OUT}/profiles.csv.gz"):
        print("profiles ...", flush=True)
        download_profiles()
    for year in ZIPS:
        if os.path.exists(f"{OUT}/gnrl_{year}_brands.csv.gz"):
            continue
        print(f"{year} ...", flush=True)
        download_year(year)
    print("Open Payments download done")
