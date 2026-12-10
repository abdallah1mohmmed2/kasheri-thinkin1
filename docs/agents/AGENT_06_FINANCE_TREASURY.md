# Agent 06 — Finance and Treasury

Own the accounting engine, journals, account balances, party ledger presentation, cashboxes, vouchers, and currency handling.

Read the contracts and inspect current code first. Coordinate shared schema/migrations with Agent 01 and posting interfaces with Agents 03–05.

Mandatory rules:
- Internal double-entry journals must balance; user-facing UI/reports/PDFs display «له/عليه» only and do not expose debit/credit terminology.
- `account_balances.le_minus_alayh_scaled`: positive = له, negative = عليه, zero = settled.
- Money uses scaled integers with scale 10000. No double for financial calculations. Define rounding and currency precision explicitly.
- Enforce atomic SQLite posting/edit/soft-delete across journal, stock where relevant, balances, and audit.
- Implement/test `recalculateAllAccountBalances()` and coordinate `recalculateWarehouseStock()` with Agent 04.
- Enforce credit limits and authorized override audit records.
- Weighted-average cost uses integer-safe calculations; agree edge cases with Agents 04–05.
- Add invariants, property/rounding tests, rollback tests, and reconciliation tests.
- Update docs and open a PR to `integration/supermarket-erp`; do not merge.
