#!/usr/bin/env python3
"""Static checks for the NODALTRA specification repository; not runtime tests."""
from pathlib import Path
import csv, json, sys

ROOT = Path(__file__).resolve().parents[1]
required = [
    "README.md",
    "specification/v4/NODALTRA_Accounting_OS_Master_Blueprint_v4.md",
    "specification/v4/contracts/openapi.yaml",
    "specification/v4/migrations/0001_full_schema.sql",
    "specification/v4/migrations/0002_controlled_posting_and_privileges.sql",
    "specification/v4/migrations/0005_day_zero_requirements_registrations_flows.sql",
    "specification/assurance/strict-contracts.md",
    "specification/assurance/logic-invariants.md",
    "specification/trust-integrity/security-privacy.md",
    "specification/trust-integrity/financial-correctness.md",
    "specification/IMPORT_STATUS.md",
]
errors = []
for item in required:
    if not (ROOT/item).is_file():
        errors.append("Missing required file: " + item)

json_files = list(ROOT.rglob("*.json"))
for path in json_files:
    try:
        json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        errors.append(f"Invalid JSON {path.relative_to(ROOT)}: {exc}")

csv_files = list(ROOT.rglob("*.csv"))
for path in csv_files:
    try:
        with path.open(encoding="utf-8-sig", newline="") as f:
            header = next(csv.reader(f))
        if not header or any(not cell.strip() for cell in header):
            errors.append("Invalid CSV header: " + str(path.relative_to(ROOT)))
    except Exception as exc:
        errors.append(f"Invalid CSV {path.relative_to(ROOT)}: {exc}")

if errors:
    print("RESULT=FAIL")
    print("\n".join(errors))
    sys.exit(1)

print("RESULT=PASS_STATIC_ONLY")
print(f"JSON_FILES={len(json_files)}")
print(f"CSV_FILES={len(csv_files)}")
print("NOTE=No PostgreSQL migrations, runtime tests, integrations, E2E, pentests or restore drills are executed.")
