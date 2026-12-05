# PMO Dashboard — Executive Project Portfolio Management

A standalone Project Portfolio Management platform for project execution, portfolio oversight, and CEO-level weekly reporting.

## System boundaries

- GitHub repository: `mohmattar-GH/PMO-Dashboard-`.
- Dedicated Supabase project: `Executive PPM Platform` (`oihawkpbtgqxxliaamxs`).
- The existing Staff Time & Performance application and its Supabase project are strictly out of scope.
- Production publishing/deployment requires explicit user approval.

## Product outcomes

1. Maintain governed project records across contracts, schedules, activities, milestones, deliverables, change requests, finance, licenses, risks, decisions, and weekly updates.
2. Provide a CEO-ready portfolio dashboard with drill-down to source records.
3. Provide independent master schedule and payments/risk timelines.
4. Provide configurable Change Request, Deliverables, Milestones, and in-app Notification Centre workflows.
5. Preserve weekly reporting snapshots and historical context.
6. Make KPI definitions, formulas, weights, thresholds, status mappings, date rules, workflow rules, and calculation methods configurable through governed configuration.

## Non-negotiable design principles

- Configurable rules are data, not hardcoded business logic.
- Every configuration version is auditable and effective-dated.
- Each weekly snapshot records the exact configuration version used; historical snapshots are not silently recalculated.
- Original baseline, approved revised baseline, forecast, and actual dates remain distinct.
- Missing or insufficient data is never interpreted as Green.
- Calculated health and PM-reported/approved status are stored separately; overrides require a reason and audit trail.
- Timeline views derive from source records; only genuinely custom events are stored as independent timeline events.
- Supabase Row Level Security (RLS) protects exposed tables and private storage resources.
- No service-role secret is exposed to browser code.

## Current implementation status — 5 December 2026

**0.1.0-rc.1 — technical release candidate for UAT, not production approval.**

The initial administrator and three initial configuration versions are active. Integrated isolated CI passed migration replay, historical snapshot generation/finalization, real local Auth and browser administration, private file upload/download, exports and stale-session access denial. Frontend CI and dependency audit passed (zero reported vulnerabilities). The live PMO database has 139 migrations, no projects or reporting cycles, and no enabled notification rules.

The product owner deferred the leaked-password protection warning. Real administrator sign-in in the intended acceptance environment, broader business UAT, remaining scope disposition and final release approval are outstanding. Publishing remains user-controlled.

- [Release candidate notes](docs/RELEASE_CANDIDATE_0.1.0_RC1.md)
- [UAT checklist](docs/UAT_0.1.0_RC1.md)
- [Release readiness history](docs/RELEASE_READINESS_2026-12-05.md)
- [Integrated CI evidence](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528023971)

## Delivery sequence

1. Establish secure platform-admin provisioning without weakening RLS.
2. Validate authentication, global roles, project memberships, and positive/negative authorization cases.
3. Implement Projects Register and Project Workspace.
4. Implement schedule, milestone, deliverable, and Change Request workflows.
5. Implement notifications, reporting/snapshots, configuration, and administration.
6. Implement finance-aware views only with explicit backend authorization; complete exports.
7. Complete CI, browser, RLS, workflow, regression, and acceptance testing before first-release sign-off.

See `docs/requirements/PRD.md`, `docs/architecture/ARCHITECTURE.md`, `docs/UI_SCREEN_SPECIFICATIONS.md`, `docs/UI_REVIEW_ROUND_1_2026-11-22.md`, and the latest project checkpoint.

