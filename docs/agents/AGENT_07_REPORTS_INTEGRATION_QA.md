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

## Mandatory parallel-work and integration policy

Read and follow `docs/INTEGRATION_AND_MERGE_STRATEGY.md` before starting. All seven agents are expected to work concurrently; do not wait for another agent to finish unless a specific shared contract blocks only that dependent change. Stay on your assigned branch, own only your domain, and do not edit another agent's feature files. Identify your intended files before editing. Shared files, schema, migrations, app registration, routing, package/build files, and shared templates require a single agreed owner; coordinate proposals instead of concurrent edits.

Build against the published contracts and use narrow local test adapters only when a dependency is not ready. Submit small, reviewable PRs to `integration/supermarket-erp` as soon as coherent work is ready. Never merge your own PR or write to `main`. Resolve conflicts by understanding both changes, not by blindly choosing one side. Continue independent work while a blocked interface is being resolved. Report status, files changed, exact tests/results, proposed contract changes, and blockers at each work checkpoint.

Do not interpret the suggested merge sequence as a serial development schedule. Development is parallel; integration/merge is continuous and dependency-aware. The project owner retains final merge approval.
