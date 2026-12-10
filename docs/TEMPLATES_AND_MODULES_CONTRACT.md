# Templates, Modules, and Accounting Contract

This document is a mandatory implementation contract for all agents.

## 1. UI templates
Implement and reuse these shared templates rather than creating inconsistent screens:
- `EntityListTemplate<T>`: searchable/filterable entity lists with consistent empty, loading, and error states; responsive layout for Android and Windows.
- `LedgerTemplate`: party/account ledger with running balance and clear «له/عليه» presentation.
- `ReportTemplate`: standard report filters, summary, tabular results, and print/export actions.
- `TransactionFormTemplate`: consistent transaction entry, validation, save/cancel, and confirmation flow.
- `PosShellTemplate`: POS shell with fast item entry, cart, totals, payment, and keyboard/touch adaptation.

RTL and Arabic-first layout are required. Use shared Design Tokens. Do not duplicate template behavior inside feature screens.

## 2. Module system
- Kernel capabilities are always enabled.
- Optional modules are controlled through persisted `enabled_modules` and `ModuleRegistryService`.
- Optional module identifiers: `pos_cashier`, `expiry_alerts`, `bulk_pricing`, `fx_audit`, `credit_accounts`, `local_device_transfer`.
- `local_device_transfer` must remain disabled and deferred. Do not implement or expose it as active functionality.
- Feature access must be checked through the registry, not scattered boolean checks.
- Home screen has nine configurable actions, managed by `DashboardActionRegistry` and `app_settings`. Validate unknown, duplicate, or unavailable actions safely.

## 3. Accounting and inventory engine
Location: `lib/core/accounting/` (coordinate exact ownership and file layout with Agent 01).
- Use balanced double-entry journal records internally. User-facing screens, reports, and PDFs must present party balances as «له/عليه» and must not expose debit/credit terminology.
- `account_balances.le_minus_alayh_scaled`: positive = له, negative = عليه, zero = settled.
- Store monetary values as scaled integers with scale 10000. No `double` for money or financial calculations. Define explicit rounding at every conversion boundary.
- Inventory costing uses weighted average cost. Snapshot the item's applicable cost at the time of sale.
- Below-cost sale policy supports `block`, `warn`, and `allow`, enforced in the domain/application layer.
- Enforce customer credit limits; exceeding the limit blocks posting unless an explicitly authorized override is recorded.
- Posting, edits, and soft deletion must be atomic SQLite transactions covering journal, stock, balances, and audit records.
- Provide maintenance/reconciliation operations: `recalculateAllAccountBalances()` and `recalculateWarehouseStock()`.

### Weighted average baseline
For a receipt that increases available quantity:
`new_average_cost = (old_quantity * old_average_cost + received_quantity * received_unit_cost) / (old_quantity + received_quantity)`.
Use integer-safe intermediate arithmetic and a documented rounding rule. Do not apply this formula blindly to returns, negative stock, or zero/negative resulting quantities; define and test those cases before implementation.

## 4. Required review checklist
- [ ] Shared templates reused; Android/Windows responsive behavior checked.
- [ ] Module state comes from ModuleRegistryService; deferred module remains disabled.
- [ ] Accounting invariants and journal balance are tested.
- [ ] Monetary values use scaled integers; no floating-point financial math.
- [ ] SQLite operations are atomic and auditable.
- [ ] File size target: 250–300 lines maximum where practical; split by responsibility.
- [ ] Functions target 30 lines maximum where practical; extract helpers.
- [ ] Design Tokens and RTL conventions are used.
- [ ] Tests cover success, validation failures, rollback, and offline behavior.
- [ ] Documentation and migration notes are updated.
