# Agent 07 — Report Data Contracts and Adapter Boundaries

Status: implementation contract proposal based on the accepted shared foundation and the feature contracts currently published on integration/supermarket-erp. It deliberately does not invent unmerged repository APIs.

## Non-negotiable report-layer behavior

- Query and adapter layers are read-only. They may select, filter, join, and structurally project authoritative values; they must not post transactions or recreate accounting/inventory calculations.
- Do not sum invoice lines to replace an authoritative invoice total, derive party balances from journal rows, recalculate COGS, convert currencies, or round stock quantities in Agent 07.
- Preserve source types and explicit nulls. Include currency code beside every money-bearing value. Never combine different currencies without an approved conversion/rate result from Agent 06.
- Use the shared SqliteDatabase lifecycle. Money reads must be supplied through the `ScaledMoneyReportReader` boundary and bound by the application integration layer to `ScaledMoneyStore.read` (or a reviewed Agent 06 read contract); do not treat legacy REAL mirrors as the calculation source.
- Every query must carry an explicit active-branch predicate where the source schema permits it. Tables without a branch key must be scoped through a documented owning relation; do not infer a branch where the schema cannot prove one.
- ReportRowMapper is structural only: it selects the columns declared by ReportDefinition, preserves values unchanged, and rejects a missing declared key. It does not format or calculate values.
- No feature-local ReportTemplate, report screen, PDF, or thermal output until the shared template implementation and printing contracts are published on the integration base.

## Required contracts by owner

| Owner | Required persisted/read contract for reports | Semantics Agent 07 must not guess |
|---|---|---|
| Agent 01 — Foundation | Managed database provider/lifecycle, schema version and migration availability, transaction executor, ScaledMoneyStore read access and supported primary-key shapes. | Connection creation, migration state, money sidecar schema, or branch-session validity. |
| Agent 02 — Catalog | Stable product identity, branch/shared-product rules, unit identity, base-unit conversion and price/cost source fields. | Product merge rules, unit conversion, or price selection. |
| Agent 03 — POS/Sales | Persisted invoice/line/payment/return read model; authoritative posted totals; status lifecycle; original invoice/line linkage; sale currency and inherited child currency. | Whether held/void/returned documents count as sales, refund allocation, payment totals, or sale/return netting. |
| Agent 04 — Inventory | Persisted batch and movement read model; quantity representation/scale; warehouse scope; expiry and FEFO semantics; valuation source and costing snapshot. | Quantity rounding, stock availability, FEFO inclusion, valuation, or COGS. |
| Agent 05 — Purchasing | Purchase draft/posted lifecycle, supplier linkage, invoice/line totals, purchase returns, receipt completion, warehouse association, currency inheritance. | Whether a draft is a liability, whether it affects stock, or when a purchase is reportable as received/posted. |
| Agent 06 — Finance/Treasury | Read-only posted journal/voucher/party-balance API; signed balance direction (positive = له, negative = عليه, zero = مسدَّد); scaled amount and currency; reversal/void semantics; currency precision and exchange-rate context. | Rebuilding balances from journal lines, choosing signs, summing currencies, or recalculating finance totals. |
| Agent 07 — Reports/QA | Report definitions, query projections, structural row mapping, filters, branch-safety tests, and reconciliation tests against owning feature results. | Any domain calculation owned by Agents 01–06. |

## Minimum evidence required before adapter integration

Each owner should publish in its PR or owned contract document:

1. Exact persisted tables/columns and stable identifiers used by the feature.
2. Read-only repository/service entry point and executor/transaction ownership.
3. Branch scoping rule, including shared/null-branch entity behavior.
4. Status lifecycle and which states are included in operational reports.
5. Authoritative money source, scale, currency inheritance, and rounding policy.
6. Quantity precision/costing semantics where applicable.
7. Return, reversal, soft-delete, and historical-row behavior.
8. Tests for branch isolation, empty results, date boundaries, null references, and reconciliation to the owning feature's authoritative result.

## Current known integration gates

- The shared foundation contract states runtime schema v10 (v8 baseline plus v9 scaled-money sidecar and v10 registries). Feature adoption of the money sidecar remains a per-owner acceptance gate.
- The document queries still read identity/status/date and line counts only; they do not calculate invoice totals. The party-ledger query obtains `alayh_amount` and `lah_amount` exclusively through the injected `ScaledMoneyReportReader`, which must be bound by the application integration layer to `ScaledMoneyStore.read`. It exposes exact integer values as `alayh_amount_scaled` and `lah_amount_scaled`, and fails closed when either sidecar value is missing. Currency remains attached to each row; no cross-currency aggregation is performed.
- `lah_alayh_ledger` has no direct branch key in Schema v8. Party-ledger reports therefore scope through branch-owned `parties` only; shared parties are excluded until Finance supplies a branch-safe ledger relation. Finance's `partyBalance` uses the same `ScaledMoneyStore.read` contract and rejects rows missing either scaled amount. Agent 07 follows that behavior rather than falling back to legacy REAL values.
- The shared templates document specifies ReportTemplate, but the integration tree currently has the contract document only; no shared implementation is available to consume.
- Printing remains blocked until the shared template implementation, approved PDF/thermal API, fonts/assets, and Android/Windows package ownership are available.


## Implemented finance-owned party-balance adapter

Agent 06 now exposes the read-only method
`FinancePostingService.partyBalance(partyId:, currencyCode:, branchId:)`.
It validates that the party is available to the requested branch, reads both
`lah_amount` and `alayh_amount` through `ScaledMoneyStore.read`, rejects
unscaled rows, and returns the signed exact result (`lah - alayh`) as
`PartyBalance.signedScaled.scaled`.

Agent 07 exposes `SqliteReportQueries.partyBalances` with an injected
`PartyBalanceReportReader`. The production binding is:

```dart
readSignedBalance: ({
  required partyId,
  required currencyCode,
  required branchId,
}) async =>
    (await financePostingService.partyBalance(
      partyId: partyId,
      currencyCode: currencyCode,
      branchId: branchId,
    )).signedScaled.scaled,
```

The report adapter selects distinct branch-owned active parties and their
ledger currencies, then delegates each party/currency pair to the finance
owner. It preserves one row per currency and never sums currencies or derives
balances from raw ledger amounts. Shared-party ledger rows remain excluded
until a branch-safe ledger relation is published.

This closes the report-side party-balance calculation gap at the adapter
boundary. It does not yet establish a production screen/call site, nor does it
provide authoritative invoice totals, sales-return netting, purchase totals,
inventory valuation, or COGS. Those remain blocked on persisted read contracts
from Agents 03–05 and finance/inventory costing integration.


## Integration checkpoint — full database and owner adapters

The report query layer now has a production constructor,
`SqliteReportQueries.fromProvider(SqliteDatabase provider)`. It awaits the
foundation-owned `provider.database` connection and binds scaled-money reads
to `ScaledMoneyStore.read` on that same connection. It does not open or own a
second SQLite connection. The injectable constructor remains available for
isolated tests and reviewed owner adapters.

A new full-schema integration test installs the complete canonical
`database/migrations/0001_initial_schema.sql`, applies the actual v9 and v10
migration implementations, and runs sales, sales-return, inventory-batch,
purchase, and party-ledger projections against the resulting runtime schema.
It verifies the full object inventory and branch isolation. Ledger money is
written/read through the actual `ScaledMoneyStore`; a missing sidecar value
must fail closed. This supplements rather than replaces the focused eleven
table query tests.

### Owner-adapter acceptance state

- **Agent 03 — POS/Sales (PR #1 open):** the current PR title and delivered
  scope establish exact-money and sale-total domain primitives, not yet a
  merged persisted invoice/return/payment read contract. Reports therefore
  expose invoice identity, status, date, currency and line count only. They
  do not derive or publish invoice totals, payment totals, COGS, or return
  netting. Add those projections only after Agent 03 publishes the persisted
  read API, status inclusion rules, and original-line linkage.
- **Agent 04 — Inventory (PR #4 open):** the feature PR is not yet merged.
  Report inventory projection remains a read-only structural view of
  Schema v8 batch/warehouse/product fields. It does not calculate available
  stock, valuation, average cost, or COGS. Adopt the owner repository/service
  once its public read contract and quantity/costing semantics are accepted.
- **Agent 05 — Purchasing (PR #11 open):** current scope is supplier and
  purchase-invoice drafts. The report query preserves invoice status and
  currency and does not infer that a draft is a liability, posted purchase,
  completed receipt, or stock movement. Purchase totals and return/receipt
  reporting remain gated on the owner's persisted lifecycle and linkage
  contract.
- **Agent 06 — Finance/Treasury (PR #9 open):** the finance branch publishes
  `FinancePostingService.partyBalance(partyId:, currencyCode:, branchId:)`
  as the authoritative signed scaled balance read. The report adapter accepts
  that result through `PartyBalanceReportReader`; the application binding
  must delegate to this API and preserve one row per party/currency. Do not
  replace it with a sum of ledger rows. Shared-party ledger rows remain
  excluded until Finance provides a branch-safe ledger relation.

The four feature PRs above remain separate and unmerged at this checkpoint.
Agent 07 does not merge or edit their branches. No feature-local report
template, report screen, navigation route, PDF, or thermal implementation is
introduced. Those remain blocked by the missing shared template implementation
and approved printing API/package ownership.
