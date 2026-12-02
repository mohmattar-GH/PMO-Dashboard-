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
