# UAT checklist | Executive PPM 0.1.0-rc.1
**Status: READ-ONLY CONFIGURATION PRECHECK EXECUTED / OWNER UAT NOT SIGNED OFF** | Candidate tested code: `6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4`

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
