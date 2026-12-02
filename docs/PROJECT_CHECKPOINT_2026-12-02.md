# Executive PPM Platform — checkpoint, 2 December 2026

## Scope and authorization
- Repository: `mohmattar-GH/PMO-Dashboard-`, main.
- Dedicated Supabase project: `oihawkpbtgqxxliaamxs`.
- The existing Staff Time & Performance application is excluded. No production publication/deployment.
- Approved UI Review Round 1 (23 November) remains the baseline.
- All reporting/workflow rules must ultimately be configurable, versioned, permission-controlled and auditable; this checkpoint does not supersede that requirement.

## Work completed this milestone
- Verified starting main `73cb150df4817460054965b36cd37092d5c9c099`; its Frontend CI succeeded (46648021553).
- Supabase migration `20261202120658_guard_commercial_approval_and_allocation` applied successfully and mirrored in repo (154fba1685a9f66b8ed283b29e3ee44e82bd932a).
  - Invoice creation draft, explicit approval with authenticated actor, time and reason (minimum eight characters).
  - Cash creation pending, explicit confirmation with actor, time and reason.
  - Finance write RLS preserved. Financial identity immutable; finalized records locked.
  - Allocation trigger requires explicitly approved invoice, including direct table inserts. Existing same-project/currency, amount limits, confirmed cash and one-way reversal guard retained.
- Payment transaction UI and allocation history integrated in project workspace (05f9ab036db05f78ab70a2f29654d998f5295918). CI run 46878054687 completed successfully.
- CR contract selection, draft linked variation creation and display implemented via existing PM-only CR variation RPC (08ebdab1dd9b826e6653c18f109f924e84c13547, ff94985d25588479a556be7918c14c8db5e7be40). No new CR approval path introduced.
- Draft invoice and pending cash edits integrated with concurrency checks (ff7172cbed427a44de98ed7fe4cacf880948f4ba, 215db90f250d7642ff20983ff531c851e289ff50).
- CR JSX type error corrected (cf63ea07466b01a0479956732a2afb73af457d00). Run 46878606617 type-check step succeeded; production build not confirmed when this checkpoint was written.

## Validation
A rollback-only SQL test used temporary synthetic user/profile/project/finance membership fixtures and authenticated database role/claims. Twelve checks passed: initial statuses, minimum reason, bypass on insert, confirmation metadata, rejection of draft-invoice allocation, approval metadata, successful allocation, over-allocation denial, finalized invoice edit denial, successful reversal, unauthorized invoice visibility denial, unauthorized allocation denial. Verified zero persistent test profiles and projects after rollback. No real user accounts provisioned. This is DB integration testing, not browser end-to-end testing.
Security advisor: existing two public SECURITY DEFINER lifecycle-function warnings (assign_project_lifecycle, transition_project_phase), one informational private RLS-no-policy finding. New commercial trigger functions do not use SECURITY DEFINER. Review and resolve lifecycle warnings before release.

## Open issues / implementation boundaries
- Commercial approval and confirmation are conservative initial fixed transitions (draft→approved, pending→confirmed). Configurable approval/routing and business-specific status mapping remain required. Finalized corrections/cancellation, contract and financial-terms governed editing, and credit-note invoice registration are not finished.
- Payment selectors limited to 200 records per source. Add server search/pagination. Commercial reports require authorized, per-currency totals; don't sum currencies.
- CR variation is immutable once created under existing DB guard; UI prevents further impact edits. Governed correction/resync/cancellation of linked draft variations is missing. Published effective CR impact config is required for submission; current routing PM-only and requester cannot self-approve. Reconcile configurable routing and schedule-change proposal UI.
- No active platform user profiles existed as of verification; real admin and role provisioning, browser authenticated functional tests, and release validation remain outstanding.
- Risk configuration, status rules, automatic escalation and KPI configuration remain unfinished. Never infer Green from missing data.
- Governance & Resources: license/weekly update/decision registration and governed workflows, deliverable registration/attachments, team administration and document storage/versioning.
- Notification Centre, configuration UI, dashboard layout controls, portfolio, master schedule, payments/risk timeline, reports/snapshots and presentation mode remain incomplete.
- CI: verify current main after all later commits, check both actual jobs. Earlier successes are not proof of later commits. No production deployment.

## Next priority
Complete commercial and CR correction/approval/configuration boundaries, then governance operations and notification inbox; connect remaining approved modules, configuration, dashboard controls, reporting and release validation. Preserve original/revised baseline distinctions and existing authorization rules.

## Governance and notification milestone — 2 December 2026
- Corrected commercial/CR CI run 46878606617 completed successfully, both jobs. Checkpoint-only CI 46878769256 also succeeded.
- Notification Centre integrated with recipient-specific filtering, stable pagination, mark read/unread, explicit immutable acknowledgement, refresh and top-bar navigation (7171acb2720ae20d3ac560f4d6acbaf9b4c3acf0). CI run 46878941804 succeeded. Notification admin rules, schedule delivery, escalation configuration/testing remain pending.
- Governance registration UI connected (23ff57661f0ce9b8b107bc2d05ae2efb09070d85 and 5e1bfa40f1d38c869f2f76babb5c048188c6e054): license registration/nonfinancial edits, weekly draft registration/edits with PM-reported health reason, open management decision requests/edits, document metadata registration under classification policy, planned deliverables with explicit unaccepted status. Contract selectors capped at 200. Document storage/versioning, governance transitions and license status configuration remain pending. Existing RLS policies retained; DB hardening and owner constraints still need review.
- Second rollback-only authenticated SQL integration test passed 13 checks: recipient isolation, read timestamp, acknowledgement, immutable acknowledgement, content update denial, unaccepted deliverable creation, direct accepted creation denied, license edit, weekly draft creation, open decision registration, document metadata creation, unauthorized license read denial, unauthorized notification update denial. Zero test profiles and projects persisted. Total 25 SQL checks passed across both tests.
- Latest observed CI before this checkpoint: 46879199825 for 5e1bfa40f1d38c869f2f76babb5c048188c6e054, completed / success. Verify current main after checkpoint.
- Outstanding modules remain: CR variation correction/schedule change proposals, governed commercial contract and financial terms editing, document attachments and team administration, weekly submission/review, decision workflow, administrator configuration/notification rules/layout, portfolio and standalone timeline/register screens, reporting and presentation, real user provisioning, browser UAT and release validation.

## Portfolio timelines, executive layout and lifecycle security — 2 December 2026

### Implemented and committed
- Supabase migration `20261202121710_extend_master_schedule_with_deliverable_and_invoice_dates` extends the existing security-invoker master schedule with source-derived deliverable submission/acceptance dates (original baseline, approved revised, forecast and actual) and invoice due dates, without copying operational records. Mirrored in GitHub commit `90c0df0404fdb20bd28973b012507dc62246d98c`.
- Standalone Master Schedule and Payments & Risk Timeline screens use the existing authorized timeline views. Project/date filters, date-basis selection, event-category visibility, separate payment and risk lanes and server pagination are implemented. Master schedule includes activity, milestone, deliverable, invoice due, contract, license, management-decision and custom event dates. Cash transaction actual dates remain in the payments timeline. Missing endpoints are identified, not fabricated. Commits `dc6ec62dad6e58bca0448565260671c2f2aa2556`, `6b249cc373f0368790ccf6f0ffec96a77b1ff3e2`, `1ba9ee466bab96094d4d405627e9e66c90620348`. CI run 46879760015 passed.
- Supabase migration `20261202121907_validate_dashboard_widget_widths` validates optional full/half-width settings for the five existing widget groups while preserving administrator-only write access, versioning and layout history. GitHub commit `1d73066f409221bc1db0df4e28a1bc50e8bf4505`.
- Executive Overview now uses administrator-managed persisted layout settings: show/hide, move up/down, half/full width, restore defaults, version-aware saves and recent audit history. The phase distribution and recent phase changes use actual authorized lifecycle views, with missing/unavailable data identified separately. Commits `926c5bb4396e813890922bc3c47fca2c8b208dac`, `6cadb4c76e588ecf7cb6f3be6c53e408bb1fbed9`, `10627942450bd19ae3028ba8cfc2697d57a18ce8`.
- Security migration `20261202122145_isolate_lifecycle_privileged_implementation` moves the two existing privileged lifecycle implementations into the private schema and preserves public invoker RPC signatures, authenticated authorization and existing business logic. Anonymous execution revoked. GitHub commit `2fa01a0cbcedf489ec355f7b00a50fcc0c6335fe`.

### Verified
- Nine additional rollback-only checks passed: two distinct deliverable timeline dates; invoice due event in master schedule; payment event in payments timeline; versioned layout width save; audit record; invalid width rejected; project viewer denied invoice and payment events; viewer denied layout changes.
- Four additional rollback-only checks passed: unauthorized lifecycle assignment and transition rejected; authorized administrator requests reach the expected missing-version and missing-assignment checks. Both anonymous RPC execute privileges verified false. Actual successful phase transition with published configuration still requires testing.
- Cumulative current-session SQL integration tests: **38/38 passed** (12 commercial + 13 governance/notifications + 9 timeline/layout + 4 lifecycle authorization). Synthetic fixtures rolled back; persisted application profiles remain zero and default layout remains version 1.
- Supabase security advisor after migration: zero warnings, one informational finding (private.reporting_formula_templates has RLS enabled without a policy). This is not a comprehensive security audit.
- Latest verified application-code CI: run 46880140419 on commit `10627942450bd19ae3028ba8cfc2697d57a18ce8`: both TypeScript type-check and production build succeeded. Migration-only run 46880354070 was in progress at observation.

### Release gaps / decisions to reconcile
- Commercial initial approval/confirmation transitions are fixed, with a single finance-role authorization model; configurable workflow and segregation rules, finalized corrections/cancellations, contract/financial-terms editing and credit-note registration remain incomplete. CR linked variation corrections, full configurable routing, schedule change proposal UI, and full acceptance tests remain outstanding; published CR configuration is needed.
- Standalone portfolio and portfolio-level CR/deliverable/milestone registers, Reports & Snapshots, Configuration, Administration and Presentation Mode remain incomplete. Project workspace equivalents for several registers already exist.
- Reporting/KPI formula/weight/threshold/date configuration UI, configuration publication, risk scoring setup, reporting lineage and management report generation still required. Financial KPI visibility and license financial-column access need explicit backend review/hardening; hiding amounts in the UI does not secure direct API access.
- Layout currently controls five widget groups with relative ordering and two widths, not every individual widget or unrestricted positioning/resizing. Timeline settings are not persisted; custom event management, cash dates in the master layer, project-timezone conversion, and advanced dependencies/export are pending. Selectors and distribution have finite loaded-record limits (up to 200 financial/contract options and 500 projects); timelines are server-paginated.
- Weekly submission/review, decision disposition, document upload/versioning, team administration, notification rules, automatic reminders/escalations and configurable governance transitions remain outstanding.
- Initial published configurations and actual user/role provisioning, authenticated browser end-to-end tests, full workflow/security regression, lockfile reproducibility and separate Deno validation remain release gates.
- No production deployment or publishing performed; Staff Time & Performance remains untouched. Implementation advanced materially but is not release-ready.
