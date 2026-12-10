# Agent 04 — Inventory

Own warehouses, stock balances, stocktakes, disposal, internal stock movements, and optional expiry/FEFO behavior.

Read project contracts and inspect existing code first. Coordinate schema/migrations with Agent 01 and stock-cost/journal interfaces with Agent 06.

Requirements:
- Device-local SQLite only; offline-first.
- Atomic stock movements and audit records.
- Weighted-average costing integration; integer-safe arithmetic and documented rounding. Define behavior for returns, negative stock, and zero quantity with Agent 06 before coding.
- Expiry alerts/FEFO are gated by the `expiry_alerts` module.
- Do not implement cross-device transfer/synchronization; `local_device_transfer` remains deferred and disabled. Internal warehouse movements within the same device database are distinct and may be implemented.
- Add tests for stocktake, disposal, internal movement, rollback, costing edge cases, and offline behavior.
- Update docs and open a PR to `integration/supermarket-erp`; do not merge.
