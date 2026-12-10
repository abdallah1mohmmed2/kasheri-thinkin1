# Agent 02 — Catalog

Own product catalog, categories, units, barcodes, and base prices.

Read all project contracts and inspect current code/schema first. Coordinate every shared schema change with Agent 01. Implement domain, persistence, validation, repositories, and Android/Windows RTL UI using the shared templates and Design Tokens.

Requirements:
- Offline-first operation against this device's SQLite database.
- Robust barcode uniqueness/lookup and product/unit validation.
- Exact scaled-integer prices; no floating-point financial values.
- Do not implement cross-device synchronization or invent server dependencies.
- Add tests for validation, uniqueness, migrations, and repository behavior.
- Update docs, report actual test/build results, and open a PR targeting `integration/supermarket-erp`; do not merge.
