# Agent 05 — Purchasing

Own suppliers, purchase invoices, supplier returns, and acquisition-cost workflows.

Read contracts and inspect current code first. Coordinate schema/migrations with Agent 01 and posting/costing interfaces with Agent 06.

Requirements:
- Offline-first SQLite operation.
- Purchase posting must atomically update supplier balance, inventory quantity/cost, journal, and audit records through agreed interfaces.
- Use scaled integers for money (scale 10000); no double financial math.
- Weighted-average cost must use integer-safe intermediate calculations and explicit rounding. Coordinate treatment of freight/other landed costs, supplier returns, negative stock, and zero quantities.
- Reuse shared transaction templates and RTL Design Tokens.
- Add tests for purchase posting, partial payments, supplier returns, cost allocation, rollback, and offline operation.
- Document changes and open a PR to `integration/supermarket-erp`; do not merge.
