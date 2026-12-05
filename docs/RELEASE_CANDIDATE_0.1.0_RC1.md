# Executive PPM Platform | 0.1.0-rc.1
**Prepared:** 5 December 2026 | **Decision:** technical candidate accepted for UAT; production release not approved.

## Candidate identity and evidence
- Repository: `mohmattar-GH/PMO-Dashboard-`. Dedicated database: `oihawkpbtgqxxliaamxs`. No Staff Time & Performance assets in scope.
- Candidate label: `0.1.0-rc.1` (package remains 0.1.0). Fully tested application revision: `6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4`. Candidate includes documentation-only updates after that revision.
- [Integrated CI 47528023971](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528023971): both jobs passed, including migration replay, reporting snapshot and Chromium/Auth/Storage regression.
- [Frontend CI 47528024022](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528024022): tested revision passed. [Independent workbook validation 47527992500](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527992500): native XLSX reader, typecheck and build passed. [Latest pre-candidate documentation-only build 47528559912](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528559912) passed.
- 139 migration records and 139 repo files at preflight; canonical SQL hash comparison previously verified. 239 distinct cumulative database checks (not a single full regression run); separate isolated integration tests passed. Production dependency audit reports zero vulnerabilities; no guarantee of absence of unknown vulnerabilities.
- Actual dedicated project state: one active administrator; one published v1 lifecycle, reporting and CR configuration each; zero projects/reporting cycles; zero enabled notification rules. No synthetic fixtures persisted there.

## Release scope and acceptance limits
| Included | Known limitation / owner decision |
|---|---|
| Project register, phase history and project-scoped operations | Initial lifecycle is sequential; initial setup and project role assignments require operator review. |
| Activities, milestones, deliverables, governed dates | Preserve original baseline; no unrestricted deletion or correction history rewriting. |
| CR impact assessments, draft variation and schedule proposals, PM final decision | Approved initial configuration is impact-only. Linear sequential/parallel review available opt-in; no arbitrary branching/rework or broad delegation. Review-slot delegation only; no PM delegation. |
| Contracts, invoices, cash, allocations, corrections and reconciliation | Internal ledger only. No bank/ERP integration, statutory credit-note generation, approved variation offset workflow or independent dual approval of financial corrections. |
| Risks, licenses, team, weekly updates, decisions and document versions | Real business risk scoring parameters unapproved; failed/orphan file cleanup and malware scanning not implemented. |
| Portfolio registers, timeline, reporting and snapshots | Published six KPIs are inventory counts; no approved weighted health, RAG or financial KPIs. Historical snapshot tests use synthetic committed fixtures; no real reporting cycle exists. Financial visibility must be approved explicitly; no cross-currency netting. |
| Notifications and presentation/export | Rules not enabled; in-app configurable one-time events, not external delivery/escalation chains. PDF rasterized, row/page limits; XLSX native, independent reader verified. |
| Administration and security | Leaked-password protection intentionally deferred at owner's request; Supabase WARN remains. Private formula-template RLS INFO intentional. Strong unique passwords and MFA where available; review before onboarding more users. |

These limitations are not automatically accepted by approval of the three initial configurations. Review and disposition them during UAT. No production publication or real UAT completion is implied.

## User-controlled test and publishing preparation (not executed)
1. Use a private acceptance environment. Prefer a disposable Supabase instance and test accounts for destructive, financial, cross-role and file tests. Never point fixture scripts in `supabase/tests` at the dedicated live database. Do not add synthetic projects/documents to the dedicated database solely for testing.
2. Select the verified RC branch and pin its commit in the hosting configuration. Node.js 22 (CI baseline), `npm ci`, `npm run typecheck`, `npm run build`, `npm run start` for a server-capable Next.js host. Static export is unsuitable for server authentication.
3. For a user-controlled acceptance/production connection to the existing dedicated PMO project, set only `NEXT_PUBLIC_SUPABASE_URL=https://oihawkpbtgqxxliaamxs.supabase.co` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` to its publishable key from the project dashboard. Never use service_role/secret key in frontend or commit credentials. Set them in host environment and rebuild. Verify the URL and Auth allowed redirect settings for the selected domain; use HTTPS for remote access. No hosting vendor or domain selected.
4. Verify backups/export and recovery procedure with the operator before importing real data. Database already contains all 139 migrations and approved definitions; do **not** reset, seed, rerun history, or apply a destructive rollback. Verify existing reporting-config-governance and weekly-reporting-snapshots edge functions and scheduler health on intended project; CI exercises DB snapshot functions, not remote edge HTTP calls or real cron delivery.
5. Complete [UAT checklist](UAT_0.1.0_RC1.md). Sign off as product owner, explicitly record any accepted limitations and security exception. Only then publish yourself. Restrict initial access to designated users. Do not activate notification rules or financial executive grants without named recipients/approval.

## Rollback and support
- Stop the rollout for unauthorized access, exposed secrets, incorrect financial/baseline updates, failed snapshot lineage, corrupt export, failed sign-in or unavailability. Preserve logs and audit history; revoke affected sessions/roles where necessary.
- Roll back application deployment to the last known good compatible revision or disable access at host if this is the first release. Do not automatically roll back schema or delete data. A future schema rollback must be an approved forward corrective migration or a separately planned restore from verified backup, with data-loss impact reviewed.
- Capture environment, pinned SHA, UTC timestamp, actor role (no passwords/keys), steps, expected/actual, screenshots redacted, relevant request IDs and severity. Retest fixes and record new candidate SHA, CI run and UAT evidence before approval.

## Sign-off
| Gate | Status |
|---|---|
| Automated technical validation | Passed |
| Initial administrator and three configurations | Verified |
| Password-protection exception | Deferred by owner; warning remains |
| Actual administrator sign-in in intended acceptance environment | Pending |
| Broader business UAT / limitation disposition | Pending |
| Backup/recovery and hosting prerequisites | Pending operator confirmation |
| Final release approval | Pending |
| Production publication | Not performed |
