# Agent 07 — Reports, Integration, and QA

## Current implementation status

- Foundation synchronized with `integration/supermarket-erp` at commit `10119c0b2ca656890fed1a0cfcd50c39ae08d5fa`.
- Current branch: `agent/07-reports-integration-qa`.
- The report UI template, print/export packages, database query layer, and report navigation are not yet present on the synchronized integration baseline.
- Added a data-source-neutral report domain slice:
  - Inclusive calendar-date range filter.
  - Display-only scaled-integer monetary formatting with explicit currency precision.
  - Party-balance labels «متبقي له», «متبقي عليه», «مسدَّد» only.
  - Immutable report metadata and unique column-key validation.
- This slice deliberately does not query SQLite, recalculate source totals, introduce a second accounting engine, or modify shared app registration/package/schema files.

## Cross-agent contract review

- Agent 03 has a POS domain slice on `agent/03-pos-sales`, including exact sale amounts and payment validation; it is not yet merged into integration.
- Agent 04 has an inventory repository slice on `agent/04-inventory`; it is not yet merged into integration. Its quantities are currently represented as floating-point values, so report quantity formatting must follow its eventual approved quantity precision contract.
- Agent 06 has finance domain models on `agent/06-finance-treasury`, including `Money` (scale 10000) and `PartyBalance`; it is not yet merged into integration. Report-side formatting is intentionally isolated pending agreement on the canonical shared import/API.
- Agent 05 currently has no commits ahead of integration in the observed branch snapshot; no purchase report source contract is available.
- Do not copy feature code across agent branches or bind production reports to unmerged APIs. The report adapters remain blocked on reviewed integration contracts.

## Next integration gates

1. Agree with Agent 06 whether reports should format `Money` directly or receive a report-safe presentation DTO, including currency precision source.
2. Agree with Agents 03–05 on read-only query contracts and date/status/return semantics.
3. Reuse the shared `ReportTemplate` once implemented by its designated owner; do not create a competing shared template.
4. Add SQLite report queries only after the official database lifecycle/transaction handle is published by Agent 01.
5. Add PDF/thermal output only after package/build ownership is coordinated and Android/Windows print constraints are verified.

## QA evidence

- Tests added for date boundaries, reversed ranges, scaled-integer formatting, negative values, signed 64-bit minimum, party-balance wording, immutable report columns, and duplicate column rejection.
- Local Flutter/Dart SDK is unavailable in this execution environment; these tests have not been run locally.
- No CI result is claimed until GitHub Actions reports a completed run for this branch.
