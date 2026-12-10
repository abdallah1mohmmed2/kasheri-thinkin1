# Agent 03 — POS and Sales

Own sales workflows, invoices, payment capture, sales returns, and optional `pos_cashier` integration.

Read the contracts and inspect current repository state first. Coordinate schema/migrations with Agent 01 and accounting posting contracts with Agent 06. Reuse `TransactionFormTemplate` and `PosShellTemplate`.

Requirements:
- Offline-first SQLite operation.
- Atomic sale posting across invoice, stock, journal, party balance, and audit trail through agreed application/domain interfaces.
- Store monetary amounts as scaled integers (scale 10000); never use double for money.
- Snapshot applicable item cost at sale time and enforce configured below-cost policy and credit-limit rules through shared domain services.
- Sales returns must reverse/adjust the original posting safely and be covered by tests.
- No transaction synchronization between devices.
- Add tests for full/partial payment, returns, rollback, rounding, and offline use.
- Document changes and open a PR to `integration/supermarket-erp`; do not merge.
