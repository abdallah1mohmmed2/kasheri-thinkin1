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

## Initial repository baseline (2026-12-11)

Inspected `integration/supermarket-erp` and `agent/03-pos-sales`. At this checkpoint the repository contains the project README and documentation only; no `pubspec.yaml`, application `lib/`, `test/`, SQLite schema/migration, POS screen, or executable Flutter project was present on the integration branch. Therefore no existing POS implementation can safely be extended, and Flutter/Dart tests cannot yet be run from this baseline. Do not claim otherwise.

## POS cross-agent contract proposal (for agreement)

This is a proposal, not an assertion that the other agents have implemented these APIs.

1. **Money:** every persisted or calculated amount is an integer in scale 10000. Conversion from user-entered decimal text must parse digits directly, apply an explicit rounding/rejection rule, and never pass through `double`.
2. **Sale command:** carry a stable invoice id/number, timestamp, customer reference (nullable for walk-in), currency, line item/product reference, quantity in the catalog's agreed exact quantity representation, unit sale price scaled, line discount scaled, and the captured unit cost scaled. The unit cost is a sale-time snapshot and must not be recalculated from later catalog/stock changes.
3. **Payments:** represent each tender as a method/reference plus an integer scaled amount. The sum of tenders may be less than or equal to the invoice total; the difference is the customer's outstanding balance. Overpayment/change behavior must be explicitly agreed and tested rather than silently creating a negative receivable.
4. **Atomic posting boundary:** a single SQLite transaction must enclose the sale header/lines, stock deduction, accounting posting, party-balance update, and audit event. Agent 01 must provide/own the transaction runner and shared transaction handle. POS must not open nested independent database connections for any of these writes.
5. **Inventory port (Agent 04):** expose a sale deduction operation that receives the shared transaction context, product/warehouse/quantity, and sale-time cost snapshot; return the authoritative cost/stock result or fail. A return operation must receive the original sale-line reference and returned quantity, with an explicit restock/disposition decision owned by Inventory.
6. **Finance port (Agent 06):** expose sale posting and sale-return reversal operations using the same transaction context. Inputs include invoice identity, currency, total, discounts, payment tenders, customer reference, and outstanding amount. Finance owns journals, cashboxes, party ledger, credit-limit validation, and authorized override audit semantics.
7. **Below-cost and credit rules:** POS asks the shared domain policies before commit. `block` rejects; `warn` requires an explicit cashier confirmation and records the decision; `allow` proceeds subject to authorization policy. Credit-limit excess is blocked unless Finance validates and records an authorized override. UI confirmation alone is not authorization.
8. **Returns:** reference original sale and original sale lines; reject quantities above the unreturned quantity; calculate refund/receivable adjustment from the original line's stored prices and discounts; never use today's price. Inventory and Finance must both participate in the same transaction.
9. **Failure semantics:** any exception from stock, finance, audit, or persistence rolls back the complete sale/return. UI reports success only after transaction commit.
10. **UI integration:** POS screen consumes the shared `PosShellTemplate` and `TransactionFormTemplate`; product lookup/barcode parsing uses Catalog-owned APIs. POS does not edit Catalog, Inventory, Finance, Foundation, shared templates, app routing, schema, or package/build files.

### Decisions requested from owners

- **Agent 01:** publish the existing SQLite schema baseline, migration/transaction API, transaction-context type, and audit append interface. Confirm who owns the initial Flutter project scaffold.
- **Agent 04:** confirm stock deduction/return port signatures, quantity representation, warehouse selection, and return restock/disposition semantics.
- **Agent 06:** confirm sale/return posting port signatures, tender/cashbox mapping, customer balance sign convention, credit-limit query/override contract, and below-cost policy source.
- **Agent 02:** confirm catalog lookup contract for SKU/barcode and the canonical product/unit/price/quantity representations.
- **Agent 07:** confirm preferred POS test integration points and UI/template availability.

Until these shared interfaces and the project scaffold exist, POS will continue independent domain-contract and validation work without creating competing schema, accounting, inventory, or application-bootstrap implementations.

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a shared interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
