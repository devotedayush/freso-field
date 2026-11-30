"""Refresh the checked-in Lucknow-region report: python3 scripts/refresh_markets.py YYYY-MM-DD."""

import argparse
import html
import json
import math
import os
import re
import subprocess
from collections import defaultdict
from datetime import date, datetime
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

SOURCE = "https://www.data.gov.in/resource/variety-wise-daily-market-prices-data-commodity"
RESOURCE = "35985678-0d79-46b4-9ed6-6f13308a1d24"
STATE = "Uttar Pradesh"
CROPS = ("Tomato", "Onion", "Potato")
DISTRICTS = {
    "Ayodhya", "Barabanki", "Fatehpur", "Hardoi", "Kanpur", "Lucknow",
    "Rae Bareli", "Raebareli", "Rae Barelli", "Sitapur", "Unnao",
}
DESTINATION = Path(__file__).resolve().parents[1] / "data" / "markets.json"


def read_url(url):
    response = subprocess.run(
        ["curl", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
         "--max-time", "30", url], capture_output=True,
    )
    if response.returncode:
        raise OSError("Could not read the published government resource")
    return response.stdout


class InsufficientObservations(ValueError):
    """The report has too few comparable markets on this day."""


def download_parameters(fetch=read_url):
    # The resource page publishes a public download URL. Keep its rotating
    # query parameters out of the repository and any saved snapshots.
    document = fetch(SOURCE).decode()
    match = re.search(r'field_datafile_url:"([^"]+)"', document)
    if not match:
        raise ValueError("The published download link could not be found")
    url = urlsplit(html.unescape(json.loads('"' + match[1] + '"')))
    if (url.scheme, url.netloc, url.path) != ("https", "api.data.gov.in", "/resource/" + RESOURCE):
        raise ValueError("Unexpected data source")
    return url, dict(parse_qsl(url.query))


def published_rows(day, crop, url, public_params, fetch=read_url):
    params = {
        **public_params, "format": "json", "limit": 1000,
        "filters[State]": STATE, "filters[Commodity]": crop,
        "filters[Arrival_Date]": day.strftime("%d/%m/%Y"),
    }
    offset = 0
    while True:
        query = urlencode({**params, "offset": offset})
        page = json.loads(fetch(urlunsplit(url._replace(query=query))))
        if page.get("status") != "ok" or page.get("index_name") != RESOURCE:
            raise ValueError("Unexpected response from the price publisher")
        records = page["records"]
        if not isinstance(records, list) or len(records) > 1000 or int(page["total"]) > 5000:
            raise ValueError("Unexpected volume of market records")
        yield from records
        offset += len(records)
        if offset >= int(page["total"]):
            return
        if not records:
            raise ValueError("Incomplete response from the price publisher")


def price(value):
    amount = float(value)
    if not math.isfinite(amount) or amount <= 0:
        raise ValueError("Unexpected source price")
    return int(amount) if amount.is_integer() else amount


def snapshot(day, *, download=None, fetch=read_url):
    url, params = download if download is not None else download_parameters(fetch)
    observations = defaultdict(set)
    for crop in CROPS:
        for record in published_rows(day, crop, url, params, fetch):
            # The search endpoint can use loose text matching on these filters.
            if (record["State"] != STATE or record["District"] not in DISTRICTS
                    or record["Commodity"] != crop):
                continue
            if datetime.strptime(record["Arrival_Date"], "%d/%m/%Y").date() != day:
                continue
            low, modal, high = (price(record[field]) for field in ("Min_Price", "Modal_Price", "Max_Price"))
            if not low <= modal <= high:
                raise ValueError("Inconsistent price range for " + record["Market"])
            key = (crop, record["District"], record["Market"], record["Variety"], record["Grade"])
            observations[key].add((low, modal, high))
        if not any(key[0] == crop for key in observations):
            raise InsufficientObservations("No comparable observations for the selected date")

    rows = []
    conflicts = []
    for (crop, district, market, variety, grade), values in sorted(observations.items()):
        if len(values) > 1:
            conflicts.append({"crop": crop, "district": district, "market": market, "variety": variety, "grade": grade})
            continue
        low, modal, high = values.pop()
        rows.append({
            "state": STATE, "district": district, "market": market, "crop": crop,
            "variety": variety, "grade": grade, "date": day.isoformat(),
            "min": low, "modal": modal, "max": high, "unit": "INR/quintal",
        })
    groups = defaultdict(set)
    for row in rows:
        groups[(row["crop"], row["variety"], row["grade"])].add((row["district"], row["market"]))
    matched_crops = {key[0] for key, markets in groups.items() if len(markets) >= 2}
    if not matched_crops.issuperset(CROPS):
        raise InsufficientObservations("Insufficient comparable markets for the selected date")
    return {
        "sourceName": "AGMARKNET via Open Government Data Platform India",
        "sourceUrl": SOURCE, "resourceId": RESOURCE,
        "sourceLicense": "Government Open Data License – India",
        "sourceLicenseUrl": "https://data.gov.in/Godl",
        "asOf": day.isoformat(),
        "coverage": "Selected central Uttar Pradesh districts. Prices are reported wholesale observations in rupees per 100 kg.",
        "selection": "One price range per date, crop, market, variety and grade. Groups with conflicting published ranges are omitted.",
        "omittedConflicts": conflicts, "rows": rows,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("date", type=date.fromisoformat, help="The market reporting day, YYYY-MM-DD")
    args = parser.parse_args()
    report = snapshot(args.date)
    encoded = json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False) + "\n"
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile("w", encoding="utf-8", dir=DESTINATION.parent, delete=False) as output:
        staged = Path(output.name)
        try:
            output.write(encoded)
            output.flush()
            os.fchmod(output.fileno(), 0o644)
            os.replace(staged, DESTINATION)
        finally:
            staged.unlink(missing_ok=True)
    print(f"{len(report['rows'])} verified rows for {args.date}; {len(report['omittedConflicts'])} conflicting groups omitted.")


if __name__ == "__main__":
    main()
