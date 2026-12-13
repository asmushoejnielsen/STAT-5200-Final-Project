"""
Step 3. Sum the Open Payments rows to one row per doctor (NPI), year, molecule and payment type.

  data/processed/payments_by_drug.csv.gz   npi, year, molecule, type, n_records, usd
      type: food = food and beverage (and education)
            comp = speaking, consulting and honoraria
            other = everything else (travel, gifts, grants, royalties)
  data/processed/payments_total.csv.gz     npi, year, n_records, usd   (all general payments)

NPI: taken from the payment row (2016 on); before 2016 looked up from the profile ID.
A row naming several molecules counts once for each, with the amount split equally.

Usage (from the project folder):  python3 code/03_build_payments.py
"""
import csv
import gzip
import os
import re
from collections import defaultdict

RAW, OUT = "data/raw/open-payments", "data/processed"
YEARS = range(2013, 2025)


def payment_type(nature):
    if re.search(r"Compensation|Consulting|Honorari", nature):
        return "comp"
    if re.search(r"Food|Education", nature):
        return "food"
    return "other"


def profile_to_npi():
    m = {}
    with gzip.open(f"{RAW}/profiles.csv.gz", "rt", newline="") as f:
        for r in csv.DictReader(f):
            npi = r["Covered_Recipient_NPI"]
            if not npi:
                continue
            for k in ("Covered_Recipient_Profile_ID", "Associated_Covered_Recipient_Profile_ID_1",
                      "Associated_Covered_Recipient_Profile_ID_2"):
                if r[k]:
                    m.setdefault(r[k], npi)
    return m


def main():
    os.makedirs(OUT, exist_ok=True)
    p2n = profile_to_npi()
    by_drug = defaultdict(lambda: [0, 0.0])
    total = defaultdict(lambda: [0, 0.0])
    for y in YEARS:
        with gzip.open(f"{RAW}/gnrl_{y}_totals.csv.gz", "rt", newline="") as f:
            for r in csv.DictReader(f):
                npi = r["npi"] or p2n.get(r["profile_id"], "")
                if npi:
                    t = total[(npi, y)]
                    t[0] += int(r["n_records"])
                    t[1] += float(r["total_usd"])
        with gzip.open(f"{RAW}/gnrl_{y}_brands.csv.gz", "rt", newline="") as f:
            for r in csv.DictReader(f):
                npi = r["npi"] or p2n.get(r["profile_id"], "")
                if not npi:
                    continue
                molecules = r["molecules"].split("|")
                try:
                    amount = float(r["amount_usd"] or 0)
                except ValueError:
                    amount = 0.0
                for m in molecules:
                    b = by_drug[(npi, y, m, payment_type(r["nature"]))]
                    b[0] += 1
                    b[1] += amount / len(molecules)
        print(f"{y} done", flush=True)

    with gzip.open(f"{OUT}/payments_by_drug.csv.gz", "wt", newline="") as f:
        w = csv.writer(f)
        w.writerow(["npi", "year", "molecule", "type", "n_records", "usd"])
        for (npi, y, m, ty), (k, a) in sorted(by_drug.items()):
            w.writerow([npi, y, m, ty, k, round(a, 2)])
    with gzip.open(f"{OUT}/payments_total.csv.gz", "wt", newline="") as f:
        w = csv.writer(f)
        w.writerow(["npi", "year", "n_records", "usd"])
        for (npi, y), (k, a) in sorted(total.items()):
            w.writerow([npi, y, k, round(a, 2)])


if __name__ == "__main__":
    main()
