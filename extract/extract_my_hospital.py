"""
Extract emergency department (ED) waiting time data from the AIHW MyHospitals API.

Step 1 (Extract) of the pipeline:
    MyHospitals API  ->  CSV files in data/raw/  ->  (later) Snowflake RAW

Data source: Australian Institute of Health and Welfare, MyHospitals Data API,
https://myhospitalsapi.aihw.gov.au/, licensed under CC BY 4.0.

Usage:
    pip install requests pandas
    python extract/extract_my_hospital.py
"""

import json
from datetime import date
from pathlib import Path

import pandas as pd
import requests

BASE_URL = "https://myhospitalsapi.aihw.gov.au/api/v1"
MEASURE_CATEGORY = "MYH-ED-WAITS"   # ED waiting times
PAGE_SIZE = 1000                    # API maximum per request
MAX_ROWS = 500_000                  # safety cap so a paging bug can't loop forever
TIMEOUT_SECONDS = 60

# Many government sites block the default "python-requests" user agent.
# Identify the client honestly, like a normal browser request would.
HEADERS = {
    "Accept": "application/json",
    "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) sahpw-portfolio-project/0.1",
}

RAW_DIR = Path(__file__).resolve().parent.parent / "data" / "raw"


def get_json(path: str, params: dict | None = None) -> dict:
    """Call one API endpoint and return the parsed JSON, failing loudly on errors."""
    response = requests.get(
        f"{BASE_URL}{path}",
        params=params,
        headers=HEADERS,
        timeout=TIMEOUT_SECONDS,
    )
    if not response.ok:
        # Show what the server said, not just the status code
        raise RuntimeError(
            f"{response.status_code} from {response.url}\n{response.text[:500]}"
        )
    return response.json()


def extract_rows(payload: dict) -> list[dict]:
    """
    Find the list of data rows in an API response.

    Responses are wrapped in an envelope, e.g. {"result": ..., "version_information": ...}.
    "result" may be the list itself, or an object that holds the list
    next to metadata such as pagination.
    """
    result = payload.get("result", payload)
    if isinstance(result, list):
        return result
    if isinstance(result, dict):
        for key, value in result.items():
            if isinstance(value, list) and (not value or isinstance(value[0], dict)):
                return value
        raise RuntimeError(f"No list of rows found. Keys in 'result': {list(result)}")
    raise RuntimeError(f"Unexpected response shape: {type(result).__name__}")


def fetch_flat_extract(measure_category: str) -> list[dict]:
    """Page through the flat data extract until every row is collected."""
    rows: list[dict] = []
    skip = 0
    while True:
        payload = get_json(
            f"/flat-data-extract/{measure_category}",
            params={"skip": skip, "top": PAGE_SIZE},
        )
        if skip == 0:
            # Keep one raw response for source analysis (what the API really returns)
            RAW_DIR.mkdir(parents=True, exist_ok=True)
            sample_path = RAW_DIR / "ed_waits_first_page.json"
            sample_path.write_text(json.dumps(payload, indent=2))
            result = payload.get("result")
            if isinstance(result, dict):
                # Print everything except the data list itself (e.g. pagination info)
                meta = {k: v for k, v in result.items() if not isinstance(v, list)}
                print(f"  'result' keys: {list(result)}  metadata: {meta}")

        page = extract_rows(payload)

        # Safety check: if the API ignores 'skip', every page is identical -> stop
        if page and rows and page[0] == rows[-len(page)]:
            raise RuntimeError("Same page returned twice: the API is ignoring 'skip'.")

        rows.extend(page)
        print(f"  fetched {len(page)} rows (total {len(rows):,})")
        if len(page) < PAGE_SIZE:
            break
        if len(rows) >= MAX_ROWS:
            print(f"  stopping at safety cap of {MAX_ROWS:,} rows")
            break
        skip += PAGE_SIZE
    return rows


def fetch_reporting_units() -> list[dict]:
    """Hospitals, networks and states, used later to build dim_hospital."""
    return extract_rows(get_json("/reporting-units"))


def save(rows: list[dict], name: str) -> Path:
    """Flatten nested JSON into columns and save as CSV with today's date."""
    df = pd.json_normalize(rows)
    # Nested lists/objects (e.g. hospital -> LHN mappings) are written as valid JSON text,
    # so Snowflake can parse them later with PARSE_JSON and FLATTEN.
    for col in df.columns:
        if df[col].map(lambda v: isinstance(v, (list, dict))).any():
            df[col] = df[col].map(
                lambda v: json.dumps(v) if isinstance(v, (list, dict)) else v
            )
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    out_path = RAW_DIR / f"{name}_{date.today():%Y%m%d}.csv"
    df.to_csv(out_path, index=False)
    return out_path


def profile(path: Path) -> None:
    """Source analysis: print the shape, columns and a sample, so we can design the schema."""
    df = pd.read_csv(path)
    print(f"\n=== {path.name}: {len(df):,} rows x {len(df.columns)} columns ===")
    print(df.dtypes.to_string())
    print("\nSample rows:")
    print(df.head(3).T.to_string())


def main() -> None:
    print(f"Extracting flat data for {MEASURE_CATEGORY} ...")
    ed_path = save(fetch_flat_extract(MEASURE_CATEGORY), "ed_waits")

    print("Extracting reporting units ...")
    units_path = save(fetch_reporting_units(), "reporting_units")

    profile(ed_path)
    profile(units_path)


if __name__ == "__main__":
    main()