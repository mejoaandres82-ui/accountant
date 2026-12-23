# Original source archive provenance

Generated from the two original ZIP files recovered from the project library on 2026-12-22.

| Archive | Files | Archive bytes | Extracted bytes | SHA-256 |
|---|---:|---:|---:|---|
| `NODALTRA_Accounting_OS_Blueprint_v4.zip` | 80 | 416,303 | 1,997,313 | `c669f1bdb444e7bb004e3c17d80011dc273ec57903e2a86b207a5da319666b91` |
| `NODALTRA_Trust_Integrity_Hardening_v1.zip` | 26 | 58,652 | 116,503 | `f510f1612a7324a0d950d33785df0097d7faf840234fe3f8133165c6e2a544ea` |
| **Total** | **106** | **474,955** | **2,113,816** | — |

## Per-file checksums

`SHA256SUMS.original.txt` records the SHA-256 of every file in its original archive. Paths are relative to the archive's top-level package directory. The two archive hashes above identify the original ZIP bytes.

## Import status — important

This commit is a provenance and verification reference only. It does **not** contain the original ZIP bytes or the 106 extracted files. The archives and extracted file content must still be committed to GitHub under an immutable source directory before Issue #1 can be completed. Existing consolidated specifications are not byte-for-byte substitutes.

## Reproduce the checks

With both original ZIPs in a local `archives/` directory and the extracted trees in `v4/` and `trust-integrity/`:

```bash
sha256sum -c SHA256SUMS.original.txt
sha256sum archives/NODALTRA_Accounting_OS_Blueprint_v4.zip
sha256sum archives/NODALTRA_Trust_Integrity_Hardening_v1.zip
```

The SHA256SUMS paths assume `v4/` and `trust-integrity/` are extracted with the same inner paths. The archive entries are separately hash-checked by their archive SHA-256 values in this README.
