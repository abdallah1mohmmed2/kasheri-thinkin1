# SQLite Schema Inventory — Version 8

## Source and verification

- Canonical source preserved in this repository: `database/schema/supermarket_erp_sqlite_schema_v8.sql`.
- Source supplied by the project owner: `supermarket_erp_sqlite_schema_repaired(1).sql`.
- SHA-256 of the supplied UTF-8 SQL: `9de0375306fa2e0cb0fae31abf2ef50608a340d6cec6a42462a1fd091512ea53`.
- Source length: 144,303 UTF-8 bytes/chars in the inspected text representation; 2,124 lines.
- Declared and executed `PRAGMA user_version`: **8**.
- Runtime used for this baseline inspection: SQLite **3.46.1**.
- The script executed successfully in a fresh in-memory database. `PRAGMA integrity_check` returned `ok`; `PRAGMA foreign_key_check` returned zero rows.

The SQL file was copied without schema redesign. The source file itself configures `foreign_keys=ON`, `journal_mode=WAL`, and `user_version=8`.

## Object counts

| Object | Count |
|---|---:|
| Tables | 90 |
| Foreign-key declarations | 230 |
| Explicit/SQLite catalog indexes | 60 |
| Triggers | 107 |
| Views | 11 |
| REAL-typed columns | 131 |

All 90 tables have at least one index when SQLite's index catalog is inspected (including indexes backing uniqueness constraints). 82 tables declare one or more foreign keys.

## Table inventory by domain

### Core identity, access and branch scope (10)
`branches`, `users`, `roles`, `role_permissions`, `user_branch_memberships`, `active_branch_sessions`, `devices`, `licensed_devices`, `tenant_licenses`, `manager_pin_events`.

### Product catalog and catalog exchange/cache (9)
`product_categories`, `products`, `product_units_barcodes`, `central_reference_catalog`, `central_catalog_units`, `catalog_cache`, `catalog_submissions_pending`, `catalog_submission_units`, `catalog_sync_state`.

### Inventory, storage, movement and cold-chain (15)
`warehouses`, `storage_locations`, `product_locations`, `stock_batches`, `stock_movements`, `stocktakes`, `stocktake_items`, `write_offs`, `unpack_events`, `refrigeration_units`, `temperature_logs`, `inter_branch_transfers`, `inter_branch_transfer_items`, `warehouse_transfers`, `warehouse_transfer_items`.

### Sales, payments, shifts and customer programs (11)
`sales_invoices`, `sales_invoice_items`, `sales_payments`, `sales_returns`, `sales_return_items`, `shifts`, `promotions`, `promotion_items`, `loyalty_programs`, `loyalty_points_ledger`, `debt_collection_logs`.

### Purchasing and supplier operations (7)
`purchase_invoices`, `purchase_invoice_items`, `purchase_orders`, `purchase_order_items`, `purchase_returns`, `purchase_return_items`, `supplier_visit_schedules`.

### Accounting, cash, people and partner finance (26)
`parties`, `chart_of_accounts`, `journal_entries`, `journal_lines`, `lah_alayh_ledger`, `cash_accounts`, `cash_transfers`, `currencies`, `currency_exchange_rates`, `vouchers`, `expenses`, `expense_categories`, `expense_budgets`, `fiscal_periods`, `fx_reprice_batches`, `fx_reprice_items`, `employees`, `employee_advances`, `payroll_runs`, `payroll_items`, `partners`, `partner_contracts`, `partner_withdrawals`, `profit_distributions`, `profit_distribution_items`, `price_cost_history`.

### Platform, reporting, audit and legacy integration structures (12)
`audit_logs`, `backup_log`, `notifications`, `report_favorites`, `report_runs`, `system_settings`, `feature_flags`, `import_jobs`, `idempotency_keys`, `sync_queue`, `sync_batches`, `sync_operations`.

## Seed data observed in the baseline script

| Table | Rows |
|---|---:|
| branches | 1 |
| roles | 7 |
| role_permissions | 44 |
| cash_accounts | 6 |
| chart_of_accounts | 26 |
| currencies | 3 |
| currency_exchange_rates | 1 |
| expense_categories | 6 |
| feature_flags | 4 |
| system_settings | 35 |
| warehouses | 2 |

The seed contains a main branch, role/permission templates, YER/SAR/USD currency rows, cash/wallet accounts and baseline settings. The inspected schema script does not seed operational sales, purchases, inventory movements, users, or journals.

## Integrity and relationship notes

- `PRAGMA foreign_keys=ON` is connection-scoped in SQLite and must be set for every opened connection, not merely during schema creation.
- The 230 FK declarations span 82 tables. Validate `PRAGMA foreign_key_check` after every migration/restore.
- The 107 triggers include update timestamps, branch-scope checks, session/membership guards, financial-period guards, posted-journal balance/immutability guards, currency consistency, audit immutability, and catalog-cache protections.
- The 11 views include party balances/totals, branch KPIs, daily sales by payment, debt/expiry/low-stock radars, currency-rate latest, inter-branch variance, journal imbalance, and audit-chain diagnostics.
- FTS5 is documented as optional in the SQL comments; the virtual-table statement is commented out and is not installed by the baseline script. Runtime code must retain a LIKE fallback.

## Existing schema structures needing policy review (preserve in v8)

- `sync_queue`, `sync_batches`, `sync_operations`: legacy operational synchronization structures conflict with the currently approved no-transaction-sync scope. Do not invoke them in new runtime code; do not drop them in the compatibility pass.
- `catalog_cache`, `catalog_submissions_pending`, `catalog_submission_units`, `catalog_sync_state`, `central_reference_catalog`, `central_catalog_units`: catalog exchange/cache workflow structures. Their exact future use must be bounded to explicit catalog import/refresh workflows; they are not permission to replicate operational transactions between devices.
- `idempotency_keys`: preserve as a compatibility object; do not assume it implies cross-device sync.
- `system_settings` already holds 35 typed settings. `feature_flags` already holds 4 feature flags. Reuse these stores where semantics fit rather than adding duplicate settings tables.
- The current script has no `enabled_modules` table and no explicit dashboard-action registry table. The module registry must therefore use a documented, versioned persistence design; do not pretend these tables already exist.

## Monetary and measurement typing inventory

The baseline has 131 `REAL` columns. The classification below is semantic, not a blanket conversion instruction.

### Monetary values — 82 columns
`cash_accounts.current_balance`; `cash_transfers.amount, fee_amount`; `debt_collection_logs.promise_amount`; `employee_advances.amount, settled_amount`; `employees.base_salary`; `expense_budgets.budget_amount`; `expenses.amount`; `fx_reprice_items.old_price, new_cost_base, new_price`; `inter_branch_transfer_items.unit_cost`; `journal_lines.dr_amount, cr_amount`; `lah_alayh_ledger.alayh_amount, lah_amount, foreign_amount`; `loyalty_points_ledger.monetary_value`; `loyalty_programs.point_monetary_value`; `parties.credit_limit`; `partner_contracts.capital_amount`; `partner_withdrawals.amount`; `payroll_items.base_salary, allowances, deductions, advances_deducted, net_salary`; `payroll_runs.total_net`; `price_cost_history.old_retail_price, new_retail_price, old_wholesale_price, new_wholesale_price, old_avg_cost, new_avg_cost`; `product_units_barcodes.retail_price, wholesale_price, purchase_price`; `products.avg_cost`; `profit_distribution_items.amount`; `profit_distributions.net_profit`; `promotions.discount_amount, bundle_price`; `purchase_invoice_items.unit_cost, foreign_unit_cost, effective_base_cost, line_total`; `purchase_invoices.foreign_amount, subtotal, discount_amount, net_total, paid_total, remaining_lah`; `purchase_order_items.expected_unit_cost`; `purchase_return_items.unit_cost, line_total`; `purchase_returns.total_amount`; `sales_invoice_items.unit_price, unit_cost, line_discount, line_total, promo_discount`; `sales_invoices.subtotal, discount_amount, net_total, paid_total, remaining_alayh, change_given, loyalty_discount`; `sales_payments.amount`; `sales_return_items.unit_price, line_total`; `sales_returns.total_amount`; `shifts.opening_cash, counted_cash, expected_cash, difference_amount`; `stock_batches.unit_cost`; `stock_movements.unit_cost`; `stocktake_items.difference_value`; `vouchers.amount`; `write_offs.unit_cost`.

### Quantities — 28 columns
`inter_branch_transfer_items.qty_sent_base, qty_received_base`; `partner_contracts.shares_count`; `products.stock_base_qty, min_stock_qty, max_stock_qty`; `promotion_items.required_qty, free_qty`; `purchase_invoice_items.qty, bonus_qty, base_qty_total`; `purchase_order_items.qty_ordered, qty_received`; `purchase_return_items.qty, base_qty`; `sales_invoice_items.qty, base_qty`; `sales_return_items.qty, base_qty`; `stock_batches.qty_base`; `stock_movements.qty_base`; `stocktake_items.counted_base_qty, system_base_qty, difference_qty`; `unpack_events.from_qty, to_qty_base`; `warehouse_transfer_items.qty_base`; `write_offs.qty_base`.

### Rates, ratios and conversion factors — 18 columns
`catalog_submission_units.conversion_factor`; `central_catalog_units.conversion_factor`; `currency_exchange_rates.rate_to_base`; `expenses.exchange_rate`; `fx_reprice_items.margin_percent`; `lah_alayh_ledger.exchange_rate`; `loyalty_programs.points_earn_divisor`; `partner_contracts.percentage`; `product_units_barcodes.conversion_factor`; `products.target_margin_percent`; `profit_distribution_items.share_ratio`; `promotions.discount_percent`; `purchase_invoice_items.conversion_factor`; `purchase_invoices.exchange_rate`; `sales_invoice_items.conversion_factor`; `sales_invoices.exchange_rate`; `sales_payments.exchange_rate`; `vouchers.exchange_rate`.

### Physical measurements — 3 columns
`refrigeration_units.min_temp_c, max_temp_c`; `temperature_logs.temp_c`.

No REAL column remains unclassified in this inventory. Quantity precision and ratio precision must be chosen by domain; neither is automatically a monetary amount.

## Scope boundary

This inventory describes the supplied schema baseline, not a claim that a Flutter/Dart runtime, repository layer, backup service, or migrations are already implemented. Those application files were not present in the inspected GitHub branch at baseline.
