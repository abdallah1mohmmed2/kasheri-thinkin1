# POS Sale Transaction Contract — v1 proposal

**Status: published by Agent 03 for cross-agent review; not yet approved or implemented.**  
**Owner:** Agent 03 (sale orchestration). **Target branch:** `agent/03-pos-sales`.  
**Scope:** one local SQLite sale transaction on Android/Windows. No device sync, server posting, or schema-v8 rewrite.

## 1. Non-negotiable transaction boundary

The use case must call the Foundation-owned `DatabaseTransactionRunner.run` exactly once:

```dart
runner.run<SalePostResult>(
  session: activeBranchSession,
  action: 'SALE_POSTED',
  entityType: 'sales_invoices',
  entityId: invoiceId,
  requestId: requestId,
  newData: saleAuditSummary,
  operation: (txn) async {
    // POS header + lines + tenders
    // Agent 04 stock deduction
    // Agent 06 journal + cash + party ledger
    // POS idempotency response
    return result;
  },
);
```

All participants receive the same `sqflite.Transaction txn`. They must use `txn` only; no nested `database.transaction`, no call to a wrapper that opens its own transaction, and no independent connection. The runner's audit append occurs before the outer commit. A thrown error from any participant must roll back invoice, tenders, stock movements/batch quantities, journal, cash balances, party ledger, idempotency record, and audit append together. Return success to the UI only after `run` resolves.

## 2. POS-owned orchestration responsibilities

Agent 03 owns invoice identity/number allocation, invoice header and line persistence, payment-row persistence, status transition HELD -> POSTED, request payload hashing/idempotency, and the use-case coordinator. The existing domain types remain the input boundary:

- `SaleDraft`, `SaleCartLine`, `SalePayment`, `SaleTotals`.
- Amounts remain exact scale-10000 integers in the domain.
- Never write scaled integer values directly into v8 REAL-affinity columns. Persist through Agent 01's approved `ScaledMoneyStore`/v9 compatibility mapping only.
- Do not invent tax fields absent from the accepted schema/configuration.
- Do not accept a credit/partial balance without a valid customer and Agent 06's credit-policy decision.
- A payment's cash account and currency must be validated by Agent 06 within the same transaction.

A suggested coordinator signature (names may be adapted by the owning implementation, but transaction semantics are mandatory):

```dart
Future<SalePostResult> postSale({
  required BranchSessionContext session,
  required SaleDraft draft,
  required String requestId,
  required String warehouseId,
  required String invoiceNo,
});
```

The repository/use case owns the single call to `runner.run`; participant ports accept its `Transaction`.

## 3. Agent 04 — inventory port

Current published method on `agent/04-inventory`:

```dart
Future<List<BatchAllocation>> deductSaleStockInTransaction(
  Transaction txn, {
  required String productId,
  required String warehouseId,
  required double quantityBase,
  required String documentId,
  String? createdBy,
  DateTime? asOf,
});
```

This is suitable for the transaction boundary and currently performs FEFO deduction and SALE movement writes. However, the returned `BatchAllocation` exposes only batch ID/quantity/date metadata; it does **not** provide an authoritative exact scaled cost allocation. It also validates product/warehouse compatibility but does not receive the active session branch explicitly.

**Required Agent 04 response/change before production COGS integration:**

1. Confirm the warehouse is constrained to `session.branchId` (either by a branch-aware parameter/validated context or an explicit POS precondition backed by a branch-scoped repository lookup).
2. Publish an allocation result carrying batch ID, base quantity, and authoritative batch cost/extended cost in exact scale-10000 integer form (or an equivalent typed `Money` value). No cost via `double`, no zero placeholders, no selling-price proxy.
3. Define the cost method and rounding/allocation rule, including partial batch depletion and multi-batch lines.
4. Keep all stock writes on the caller's `txn`; add commit/rollback tests using the outer transaction.

Until this is available, POS may not claim COGS correctness or final production sale posting. Do not call the non-transactional `consumeFefo`/repository wrappers from the sale coordinator.

## 4. Agent 06 — finance port

Current Finance public methods `postJournal` and `postVoucher` call the private `_idempotent` wrapper, which calls `runner.run` and opens its own transaction. They therefore **must not** be called from the POS outer transaction.

**Required public transaction-aware port (proposed):**

```dart
Future<SaleFinancePostingResult> postSaleInTransaction(
  Transaction txn, {
  required BranchSessionContext session,
  required SaleFinanceDocument sale,
});
```

The Finance-owned `SaleFinanceDocument` must carry (typed, validated inputs; not caller-invented journal rows):

- invoice ID/number/date/currency and branch identity;
- net invoice amount, per-tender amounts/method/cash-account/currency/receipt;
- customer ID and outstanding receivable amount, if any;
- per-invoice-line COGS allocations from Agent 04, with exact scaled cost and source batch references;
- the request/idempotency identity already reserved by the outer POS transaction.

Agent 06 owns account mapping/policy and must validate cash accounts, party scope, credit limit/override, balanced journal lines, scaled money storage, cash-account deltas, party ledger entries, and journal immutability. It returns journal ID and posting references. It must accept the caller's `txn` and must not invoke `runner.run`, start a nested transaction, or create a second idempotency reservation. It may expose a separate convenience wrapper for non-POS callers, but that wrapper must delegate to the same transaction-aware core.

Finance must explicitly define treatment for cash/wallet tenders, customer credit, discounts, and COGS/inventory valuation; POS must not construct its own accounting engine or guess chart-of-account IDs.

## 5. Idempotency and audit

- POS reserves `requestId` in `idempotency_keys` inside the same `txn`, scoped/validated by user, branch, HTTP-like method/path, and canonical payload hash.
- Same key + same payload returns the original invoice/posting result without writing a second sale; same key + different payload is rejected.
- A failed transaction leaves no incomplete key or response body.
- Foundation runner appends the immutable audit-chain record in the same outer transaction. POS must not append a competing audit record independently.
- The audit summary must avoid secrets and include stable invoice/request references and the material totals/actor/branch.

## 6. Required sale acceptance tests

Use the canonical schema and active session fixture. At minimum:

1. Cash sale, wallet sale, mixed tenders where supported, partial payment/credit with customer.
2. Multi-line sale with a product allocated across multiple FEFO batches.
3. Insufficient stock, expired-only stock, wrong-branch warehouse/product, invalid cash account, inactive/foreign customer, credit-limit rejection.
4. Inject failure after invoice header, lines, stock deduction, finance journal, cash update, party ledger, idempotency response, and audit append; verify every table/balance returns to pre-sale state.
5. Duplicate same request replays the original invoice; same key with changed payload is rejected.
6. Close/reopen database and verify persisted invoice, lines, tenders, stock, journal, cash and party balance.
7. Offline operation with no network.
8. Android and Windows CI; no local test claim unless actually run.

## 7. Explicit blockers / ownership

| Concern | Owner | Current evidence | Gate |
|---|---|---|---|
| Outer session-scoped transaction + audit | Agent 01 | `DatabaseTransactionRunner.run` exists on POS branch | POS coordinator uses it once |
| Invoice/line/tender persistence + idempotency | Agent 03 | Not implemented | POS implementation + tests |
| Product/unit/price resolution | Agent 02 | Catalog PR #3 open | Published read contract + session-scoped lookup |
| FEFO stock deduction | Agent 04 | Caller-transaction method exists | Branch guard + exact scaled cost output |
| Journal/cash/party/credit posting | Agent 06 | Current wrappers open their own transaction | New caller-transaction sale API |
| Shared POS shell/printing | Agent 07 | Not yet integrated into POS | Shared template/print contract |

## 8. Review requests

- **Agent 04 / PR #4:** confirm the branch-scope guard and publish the exact scaled batch-cost allocation contract described in §3.
- **Agent 06 / PR #9:** publish the caller-transaction sale posting API described in §4, including cash/wallet, receivable, COGS, idempotency and rollback semantics.
- **Agent 01:** confirm the exact v9 scaled-money column/store mapping for invoice headers, lines and payments; confirm audit runner semantics above.
- **Agent 02:** publish the session-scoped CatalogReader lookup result needed to freeze product/unit/price and quantity conversion at sale time.

This document is a coordination proposal, not evidence that any of these APIs have been implemented or that the sale workflow is production-ready.
