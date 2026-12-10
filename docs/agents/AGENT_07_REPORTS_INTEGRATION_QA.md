# Agent 07 — Reports, Integration, and QA

Own reporting framework, official PDF output, thermal printing, cross-feature integration, and integration QA.

Read the contracts and inspect the actual repository first. Do not fabricate modules or test results. Coordinate report data contracts with feature agents and shared schema with Agent 01.

Requirements:
- Reuse `ReportTemplate` and the standard report design conventions; Arabic RTL.
- Reports and PDFs show party balances as «له/عليه» only, never internal debit/credit terminology.
- Use exact scaled-integer values and explicit formatting/rounding; never recalculate financial totals with double.
- Validate Android and Windows output. Flutter Web is out of scope.
- Test report totals against source ledgers, PDF rendering, thermal layouts, and integrated workflows.
- Run available project-wide tests/builds and report exact commands, environment constraints, and observed outcomes.
- Do not merge PRs. Open integration/QA PRs to `integration/supermarket-erp` and provide a release-readiness report.
