# UAT checklist | Executive PPM 0.1.0-rc.1
**Status: EXTENDED TECHNICAL REGRESSION PASSED / OWNER UAT NOT SIGNED OFF** | Candidate tested code: `6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4`

Use isolated acceptance data and designated test roles (admin, PM A, PM B, finance, team lead, executive viewer, project viewer, unrelated user). Create independent projects A and B and a synthetic USD contract (1,000), milestone, deliverable, invoice (100), receipt (80) and private documents. Never run fixture scripts against the dedicated PMO database. Do not use real confidential material or passwords in evidence. If no isolated environment is available, perform only read-only administrator sign-in and configuration checks on the dedicated project until an acceptance environment is arranged.

Record **Pass / Fail / Blocked / N/A** plus evidence and tester for every case. Every P0 must pass; other failures require correction or explicit product-owner disposition. P0 = release blocker, P1 = required functional acceptance. Owner UAT remains pending; automated CI and read-only configuration evidence are recorded separately.

| ID | Priority | Role / test | Expected result | UAT result |
|---|---|---|---|---|
| U01 | P0 | Admin signs in; sign out; open restricted page unauthenticated | Correct account/profile, authenticated navigation; login required after sign-out | Pending |
| U02 | P0 | Admin confirms an account created in Supabase Auth, onboards/assigns roles via governed directory; attempt self escalation | Only authorized roles assigned; self-escalation denied; reasons logged | Pending |
| U03 | P0 | PM A / outsider try project B records and direct API | No unauthorized rows or mutations | Pending |
| U04 | P0 | Deactivate viewer while session exists | Access immediately denied; revoked roles not automatically restored | Pending |
| U05 | P1 | Admin creates project A with PM and optional lead | Unique reference, ownership and membership recorded | Pending |
| U06 | P0 | Assign Discovery; PM transitions to Initiation; try skipped phase or blank reason | Valid move/history; invalid move denied | Pending |
| U07 | P1 | Add activity/milestone and forecast; inspect timeline | Original, revised, forecast, actual distinct; source data reflected | Pending |
| U08 | P0 | Request milestone rebaseline; authorized decision; attempt original date mutation | Original unchanged, revised date/history retained; unauthorized edit denied | Pending |
| U09 | P1 | Submit deliverable; return for changes; resubmit and accept | Version and decision history retained; actual dates and state reflect workflow | Pending |
| U10 | P0 | CR draft with eight impacts, missing required assessment, submit and self-approve | Missing assessment or N/A reason blocked; requester cannot decide | Pending |
| U11 | P0 | PM accepts CR with schedule change and matched +150 variation | Revised contract 1,150; original remains 1,000; revised milestone applied atomically | Pending |
| U12 | P0 | Submit competing CR to same baseline; accept first then second | Stale second acceptance fails; no partial application; prior dates retained | Pending |
| U13 | P1 | Draft variation withdraw and replace; reject CR | Withdrawn/rejected versions retained; no approved totals change | Pending |
| U14 | P0 | Optional staged workflow in isolated config: sequential/parallel; grant/revoke/expire scoped delegation | Ordered roles and distinct reviewers; no early final approval or expired/PM delegation | Pending |
| U15 | P0 | Finance approves invoice 100 and confirms cash 80, allocates 40 | Outstanding 60, unallocated 40; no currency mixing | Pending |
| U16 | P0 | Attempt cancel invoice/reverse cash with allocation; reverse allocation then correct | First action blocked; corrected original amount and decision preserved; totals exclude corrected records | Pending |
| U17 | P0 | Viewer/executive without grant requests finance values; grant/revoke explicit executive scope | Unauthorized amounts invisible; authorized per-currency indicators only; revocation effective | Pending |
| U18 | P1 | Risk and license registration; inspect missing thresholds | No unsupported score or inferred Green; license dates shown without restricted renewal amounts | Pending |
| U19 | P1 | PM submits weekly update; independent admin returns/reviews | Review states/history and reason; submitted content locked | Pending |
| U20 | P1 | Request management decision; assign owner; decide and close | Independent decision, immutable outcome, reason and audit history | Pending |
| U21 | P0 | Upload text/PDF document version, download, compare file; unauthorized viewer/outsider try restricted doc | Exact bytes; classified access denied; no overwrite; failed upload not visible as uploaded | Pending |
| U22 | P1 | Enable temporary in-app test notification rule; trigger supported event; read/ack | Correct eligible recipients only; no duplicates; recipient-only read/ack | Pending |
| U23 | P1 | Compare projects and filter master schedule, payments/risk timeline | Values and date basis align with visible source records; no unauthorized amounts | Pending |
| U24 | P0 | Close cycle, supersede config or change sources after close, generate/finalize via UI | Historical snapshot uses closure lineage and values; finalization immutable | Pending |
| U25 | P1 | CEO presentation live/historical, fullscreen, page controls, Excel and PDF | Authorized data, correct period/labels, files open, no inferred historic finance or health | Pending |
| U26 | P1 | Config editor and dashboard layout; inspect draft/published versions | Effective config and layout audit; published rules immutable; missing values remain unknown | Pending |
| U27 | P1 | Confirm approved six count KPIs and eight required CR impacts | No unapproved weights, RAG thresholds or financial scoring; correct configured labels | DB configuration verified; UI/owner acceptance pending |
| U28 | P0 | Run release CI at candidate revision; inspect backup/recovery plan and environment identity | Green CI, correct project, no service secret in client, documented recovery owner | CI and environment verified; backup/recovery pending |

## Evidence and exception register

For each failure capture ID, environment, commit SHA, test role, UTC timestamp, expected, actual, evidence reference, severity, owner and retest result. No production data in test attachments. Approved limitations listed in [release candidate notes](RELEASE_CANDIDATE_0.1.0_RC1.md) are not accepted until explicitly dispositioned; leaked-password protection alone was deferred by owner on 5 December.

| Sign-off | Name / decision / date |
|---|---|
| Actual administrator sign-in | Pending |
| Business UAT owner | Pending |
| Security and outstanding exception disposition | Pending |
| Operations / backup and recovery | Pending |
| Product owner final release approval | Pending |
| Publishing confirmation (user-controlled) | Pending |

## Read-only pre-UAT evidence — 5 December 2026

Tester: automated assistant, privileged read-only database inspection and GitHub CI evidence. No user impersonation, credential collection, project creation or owner sign-off. Candidate application SHA remains `6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4`. Dedicated PMO database only.

| Check | Evidence | Result |
|---|---|---|
| U01 prerequisite | One confirmed Auth identity with active profile and active platform-admin assignment | Pass for provisioning only; actual sign-in pending |
| U06/U26 prerequisite | Seven active published lifecycle phases in order: Discovery, Initiation, Planning & Design, Execution, Testing & Acceptance, Deployment & Go-Live, Closure & Handover; seven transition rules | Pass for configuration presence; transition behavior and UI pending |
| U27 KPI configuration | Six active count_v1 metrics: contracts, deliverables, licenses, milestones, risks, activities. All six KPI weights null; six reporting dimension weights null; missing-data status not_reported; no published reporting rule parameters | Pass for inspected configuration; UI labels and behavior pending |
| U27 CR configuration | Eight required dimensions: scope, schedule, cost, resources, risk, contractual, licenses, operational readiness; impact_only mode | Pass for inspected configuration; UI acceptance pending |
| U28 technical evidence | [Integrated CI 47528023971](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528023971); [Frontend CI 47529241179](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47529241179) at checkpoint 2111328 | Pass for CI; operator recovery and hosting confirmation pending |
| Data isolation | Zero projects, reporting cycles and enabled notification rules | Pass for clean initial state; no synthetic records added |

Existing integrated CI provides partial evidence for U01, U03, U04, U21, U24, U25, U26 and U28. It is not actual acceptance of these cases: isolated synthetic accounts, DB snapshot tests and a limited browser flow are not the complete business UAT. No full case has been signed off. The remaining cases require an isolated acceptance environment and designated test roles. Do not run mutation fixtures against the dedicated database.

## Operator handoff

1. Start the candidate locally or on a private acceptance host following the RC1 runbook (Node 22, npm ci, build, start; publishable key only). Verify host/environment before connecting to the dedicated project. Use the already provisioned account for read-only U01/configuration checks, without sharing its password.
2. For business UAT use a separate disposable environment and synthetic role-specific accounts. Execute U01–U28 with expected vs actual evidence, particularly commercial U10–U17 and reporting U24. Do not mark P0 cases passed based solely on these prechecks.
3. Verify the intended backup mechanism, latest successful backup, recovery owner, restore procedure and agreed recovery objectives. Test restore only into a separate environment; no reset/restore of dedicated PMO project. Backup status and recovery ownership not available from the current inspection.
4. Record actual UAT results and explicitly disposition release limitations. Owner approves and publishes only after mandatory gates are met.


## Extended technical UAT execution — 5 December 2026

**Owner UAT remains unsigned.** Automated regression evidence is separate from actual product-owner acceptance. All new test fixtures are restricted to the disposable loopback CI environment; no changes to the dedicated PMO database.

Verified completed run [47534458266](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47534458266), test revision `523ef60e8e4ae8a1d1695d7f50501b079f5382c6`: both jobs succeeded. Log markers confirm snapshot replay, real Auth/API isolation, financial reconciliation/corrections, admin exports and document transfer, and stale-JWT deactivation. U15/U16 automated commercial workflow evidence passed (browser actions with administrator authorization plus authenticated API assertions); U17 viewer restriction partially covered. This is not an independent finance-role business sign-off.

| Cases | Extended coverage | Technical evidence |
|---|---|---|
| U02–U05 | Governed onboarding, self-escalation denial, project ownership, two-project isolation; existing browser deactivation | Extended API assertions and earlier deactivation passed |
| U06, U26 | Publish seeded lifecycle, initial assignment, valid transition, skip/reason denial, immutable published lifecycle and CR definitions | Extended API assertions passed |
| U07–U09 | Milestone/activity dates, independent rebaseline and history, two deliverable submissions, changes required and formal PM acceptance | Extended API assertions passed |
| U10–U13 | Eight impact assessments, missing N/A reason, matching variation, atomic schedule/financial application, stale baseline rollback, self-approval denial, withdrawal/replacement, rejection, implementation/verification/closure | Extended API assertions passed |
| U14 | Existing isolated sequential review, SLA, delegation revoke/expiry checks; new parallel approval and PM non-delegation tests | Prior sequential/SLA suite passed; parallel assertions passed |
| U15–U16 | Invoice 100, confirmed cash 80, allocation 40, outstanding 60, unallocated 40, cross-currency rejection, guarded reversal and retained correction history | **Passed**, run 47534458266 |
| U17 | Executive project-scoped visibility and revocation; per-currency values | Extended API assertions passed; prior viewer denial passed |
| U18 | Risk score remains null without approved scoring; license dates and restricted renewal amount | Extended API assertions passed |
| U19–U20 | Weekly draft/submission/return/review; independent management decision, closure and locked outcome | Extended API assertions passed |
| U21 | Actual browser text file upload/download and byte comparison, outsider access, classified metadata and overwrite denial | Prior suite passed; PDF upload and incomplete upload cases remain |
| U22–U23 | Project-specific CR notification, recipient acknowledgement, duplicate denial, source-aligned timeline/portfolio data | Extended API assertions passed |
| U24 | Closure lineage, post-cutoff data isolation and immutable finalized snapshots | Prior isolated DB regression passed; historical UI workflow remains pending |
| U25 | Live presentation mode and actual Excel/PDF download | Prior browser regression passed; historical presentation/fullscreen and complete owner usability review remain |
| U27 | Published six count KPIs and eight CR dimensions | Live configuration precheck passed; owner UI verification pending |
| U28 | Integrated CI, environment isolation, no test service key in frontend process | Expanded CI passed; backup/recovery confirmation pending |

Extended authenticated API regression commits: `5c120fc5ebce5277ad22094cbc941a9b77537b12`, `8ebef4d2bfc77f657d965fe57e4b38bfe15aab01`, `f22893d7e26c3bd5085c566c665658a1e5b9e983`. Syntax checks passed. The expanded tests passed in run 47535544837; see verified results below. The tests use the existing CI trigger on main; they do not deploy the application. Browser-level coverage for the additional business actions is not yet complete.

Remaining operator gates: actual confirmed administrator sign-in on a private acceptance host, business UAT including UI/UX checks not covered by automated evidence, backup/recovery evidence (latest backup, restore rehearsal in a separate environment, recovery owner and objectives), explicit disposition of candidate limitations and final release approval. No passwords or service credentials requested. Production publishing is user-controlled.

## Verified results and remaining browser regression — 5 December 2026

[Integrated CI 47535544837](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47535544837), test revision `f22893d7e26c3bd5085c566c665658a1e5b9e983`, completed at 15:22:27 UTC with both jobs successful. Verified log markers: CR impact/application/stale-baseline/closure; delivery/rebaseline/acceptance; weekly reporting/decisions; onboarding/cross-project isolation; lifecycle transitions; executive financial scope/revocation; risk/license/portfolio read models; notification recipient/acknowledgement; parallel review/PM final decision. Existing commercial browser, Auth/Storage, export, snapshot and deactivation markers also passed. This supersedes earlier pending technical results; the owner UAT result column remains independent.

Added historical presentation, historical export, section navigation/fullscreen (or supported fallback), generated PDF roundtrip and interrupted upload/failure recording tests at `cf6a3c144515142a5e438356c54474a9b42d8e4d`. Syntax validation passed; [isolated run 47536724171](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47536724171) in progress at inspection. Do not sign off new assertions before logs are verified. U24 actual Edge Function/browser close-build-finalize remains separate. No user credentials or remote test data used.

Operations evidence and explicit decision fields: [Final acceptance and recovery runbook](FINAL_ACCEPTANCE_AND_RECOVERY_RC1.md).

## U21 interrupted-upload corrective action — 5 December 2026

Run [47536724171](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47536724171) confirmed historical presentation, historical exports and fullscreen, but timed out waiting for the interrupted-upload warning. Source inspection identified that the document list refresh cleared action errors. Fixed separate list-load and action feedback in application commit `4cfb67e68b9ffbda53a04f6f4cd99c1d8d210b04`. Strengthened the U21 test at `171579b1babaa86a877c2425672dee5250e27c9a` to prove the Storage POST was interrupted, verify pending reservation and denied download, reject finalization without an object, and retain the recorded failure. Frontend CI [47538282090](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47538282090) passed; corrective integrated CI [47538281988](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47538281988) in progress at inspection. U21 remains pending integrated confirmation and owner acceptance. The previous application revision remains the last fully validated candidate until the corrected revision passes. No remote database changes or production deployment.


## U21 closure and U24 browser/Edge validation — 14 December 2026

Corrective integrated [CI 47538281988](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47538281988) completed successfully on 5 December 2026. Verified `UAT_PDF_ROUNDTRIP_AND_INTERRUPTED_UPLOAD_PASSED`, historical presentation/fullscreen, commercial, Auth/Storage, snapshot and all nine extended UAT API markers. U21 interrupted upload is technically closed. Corrected application revision `4cfb67e68b9ffbda53a04f6f4cd99c1d8d210b04` is now validated by integrated revision `171579b1babaa86a877c2425672dee5250e27c9a`. Earlier pending status is superseded.

U24 real browser/Edge Function regression committed at `ee1eed4f96b88dc8f051e023f72e721a3e9cd8a9`. Disposable local workflow checks anonymous and outsider denial, actual create/close/build/finalize HTTP actions, frozen configuration lineage after supersession, historical milestone count excluding a later committed change, finalized metric immutability, duplicate build denial, restricted historical access, visible stored KPI, CSV and snapshot presentation. UTC browser context set explicitly. No mocked function responses, no live database mutations. Syntax validation passed; [CI 49266797205](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/49266797205) submitted. CI trigger extended to Edge Function source changes at `47518ba5164989d71db52e4e0985bb0d87dbbb40`. Do not mark U24 browser/Edge passed without matching log evidence. All owner sign-offs, hosting and actual recovery remain separate.


## U24 locator corrective action — 15 December 2026

Run 49266797205 passed dependency audit, clean replay, security catalog, snapshot database regression, Auth/API and historical presentation/export before failing at the exact Reason label text locator in snapshotAction. Source review confirmed a labeled textarea. Test-only commit `177faa09c98062cc62e3568b266d4308bdbcf41e` replaces the text filter with an exact accessible textbox name. All workflow and authorization assertions remain intact. Corrective integrated CI must pass before U24 technical closure. No live database changes or deployment.


## U24 presentation locator correction — 15 December 2026

Corrective run 49490200505 progressed beyond the Reason field through cycle closure, build, finalization, KPI, access denial and CSV assertions, then timed out at the presentation heading. Source inspection confirms presentation mode hides the Weekly reporting cycles heading used to scope the original locator. Test-only commit `e9d3ba6907fb09a9d95c5b63cff7929041a7268e` scopes presentation assertions by its active heading, verifies cycle code and restores Snapshot details after exit. Integrated retest required; no application/database changes or deployment. Owner UAT remains unsigned.


## U24 technical closure — 15 December 2026

Verified corrective commit `e9d3ba6907fb09a9d95c5b63cff7929041a7268e`: frontend CI [49497674307](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/49497674307) and integrated release validation [49497674296](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/49497674296) completed successfully (all four jobs). Integrated browser log confirms `UAT_SNAPSHOT_BROWSER_EDGE_CLOSURE_LINEAGE_FINALIZATION_PASSED`. U24 browser/Edge regression is technically closed. Owner UAT, actual administrator sign-in, operations/recovery evidence, limitations disposition and final release approval remain outstanding. No production deployment or live database mutation.
