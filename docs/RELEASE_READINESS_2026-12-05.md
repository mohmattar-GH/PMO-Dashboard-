# Executive PPM Platform — release readiness
**Status: NOT APPROVED FOR RELEASE** · 5 December 2026

Scope: `mohmattar-GH/PMO-Dashboard-` and dedicated Supabase project `oihawkpbtgqxxliaamxs`. Do not deploy or publish the frontend, change Staff Time & Performance, or apply old migrations to an already migrated database.

## 1. Initial administrator bootstrap

Current verified state: zero Auth users, application profiles or projects. One Standard Project Lifecycle v1 draft exists; no published reporting or CR configuration and no finalized snapshots.

1. Confirm the intended initial administrator's work email and display name. Use the PMO project's Supabase Auth dashboard, not the Staff Time project. Create or invite the real account through Auth and complete confirmation. Never put passwords, secrets, service keys or access tokens in the repository or chat.
2. Verify the exact confirmed Auth user UUID. The first platform administrator cannot be created through the in-app directory because that directory itself requires an existing active administrator.
3. With explicit authorization for this identity, a trusted database operator should use the one-time privileged bootstrap below. Set the UUID and display name in the placeholders, review project identity, then run in a single transaction. The script intentionally rejects any previous active admin assignment and does not create an Auth account or reset passwords.

```sql
begin;
select set_config('app.bootstrap_user_id','REPLACE_WITH_CONFIRMED_AUTH_UUID',true);
select set_config('app.bootstrap_display_name','REPLACE_WITH_APPROVED_DISPLAY_NAME',true);
do $bootstrap$
declare
 u uuid:=current_setting('app.bootstrap_user_id')::uuid;
 n text:=btrim(current_setting('app.bootstrap_display_name'));
 assignment_id uuid;
begin
 perform pg_advisory_xact_lock(hashtextextended('ppm_access_administration',0));
 if exists(select 1 from public.user_global_role_assignments where role_code='platform_admin' and status='active') then
  raise exception 'Bootstrap prohibited: administrator assignment already exists';
 end if;
 if not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then
  raise exception 'Confirmed Auth identity required';
 end if;
 if n='' or n like 'REPLACE_WITH_%' then raise exception 'Approved display name required';end if;
 if exists(select 1 from public.user_profiles where user_id=u and not is_active) then raise exception 'Do not reactivate an inactive account through bootstrap';end if;
 insert into public.user_profiles(user_id,display_name,is_active) values(u,n,true)
 on conflict(user_id) do update set display_name=excluded.display_name,updated_at=now();
 insert into public.user_global_role_assignments(user_id,role_code,status,reason)
 values(u,'platform_admin','active','Explicitly authorized first administrator bootstrap') returning id into assignment_id;
 insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data)
 values(null,'initial_admin_bootstrap','public','user_global_role_assignments',assignment_id,'Explicitly authorized first administrator bootstrap',jsonb_build_object('user_id',u,'role_code','platform_admin'));
end $bootstrap$;
commit;
```

The privileged script is a manual runbook, not a new exposed RPC. No real bootstrap was executed. After sign-in confirm the account can use Administration and Configuration; add additional authorized users through the in-app governed directory.

## 2. Business configuration approval

- Review the seeded Standard Project Lifecycle draft (phase names, order, allowed transitions, terminal states). Publish only the approved baseline; verify lifecycle administration route or governed operator procedure before first project setup.
- Approve reporting dimensions, weights, formula mappings, missing-data policy, overall thresholds and critical dimensions, risk probability/impact scales and scoring weights. The example regression values are synthetic and must not be used as production decisions.
- Approve CR impact dimensions, decision authority, staged-review role order, SLA, required fields and escalation recipients. Use the impact-only mode if staged definitions are not approved.
- Approve notification rules, acknowledgement requirements, project override policies and explicit financial visibility grants. Do not enable real notifications until recipients are confirmed.
- Configure project/client/portfolio master data and initial roles. Confirm the first reporting cycle dates, time zone and cutoff; agree that actual closure visibility is distinguished from scheduled cutoff.

## 3. Release verification gates

| Gate | Acceptance evidence |
|---|---|
| Migration inventory | Canonical database migration names and normalized SQL blob hashes match repository. Do not treat parity as proof of clean replay. |
| Clean database replay | Isolated CI migration replay succeeds on disposable database. |
| Historical snapshot | Separate committed transactions prove closure lineage survives supersession, post-closure source changes excluded, finalization and immutability. |
| Security | Authenticated role isolation across projects, commercial metrics, classified docs, delegation, snapshot metadata, inactive profiles; anonymous access denied; no high/critical security findings. |
| Real Auth and Storage | Sign-in/out, account deactivation/session handling, actual upload/download and unauthorized file access, incomplete uploads, document permissions. |
| Browser UAT | Project workspace, CR approval, financial correction/allocation, document versions, weekly reviews, reports, fullscreen and Excel/PDF exports. |
| Dependencies | Reproducible `npm ci`, typecheck, build, export smoke tests; review outstanding moderate dependency advisories. |
| Remaining functional scope | General action-level delegation, arbitrary branching/rework, financial correction separation of duties, historical financial classification, full escalation chains: explicitly accept or close before release. |
| Publishing | User approval of verified release candidate; user performs publishing. |

## 4. Automated validation

`.github/workflows/release-validation.yml` runs an isolated local Supabase replay, rollback SQL and multi-transaction snapshot regression, plus production dependency audit. The local snapshot test commits synthetic fixtures only inside the disposable CI environment; never point it at the remote project. Initial local startup failed before tests ran; diagnostic retry remains to be verified. Existing frontend CI now uses the committed lockfile and `npm ci`.

Release readiness is a gate, not a percentage. No production deployment is authorized or performed.

## 5. Updated evidence — 5 December 2026, post-publication
- Initial confirmed administrator is provisioned and authorized; all three approved initial v1 definitions are published, effective 2026-12-05 12:09:35 UTC. No real projects/reporting cycles/snapshots have been created. Unweighted inventory KPIs do not constitute calculated performance scoring.
- **Passed:** isolated release-validation run [47518206213](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47518206213) replayed all 139 migrations and completed the multi-transaction snapshot suite, including superseded configuration lineage, historical project state, historical KPI, finalization, immutable metric/summary, executive metadata and outsider restrictions. This is disposable environment evidence, not remote production snapshot data.
- **Passed:** frontend typecheck/build and binary export smoke tests after active-profile and finalized-snapshot UI fixes ([47527472049](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527472049)).
- **Passed:** seven live database catalog security assertions; all exposed public tables RLS-enabled, no anonymous operational relation privileges, authenticated readable views security-invoker, no authenticated/anonymous executable public security-definer function, document bucket private, active-profile restrictive policies on operational tables, no direct CR approval row writes. Persisted as supabase/tests/release_security_catalog.sql.
- Added real local Auth/Chromium/Storage regression `tests/local-browser-release.mjs`, isolated loopback environment, random fixture credentials and project/document data. Includes actual password sign-in, admin/navigation, live Excel and PDF browser downloads, private document upload/finalization/download and byte comparison, outsider read denial, classified document isolation, overwrite denial, viewer deactivation and stale JWT denial. Current run [47527598654](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527598654) must pass before claiming completion. Service key removed from Next build and server process. No actual user password is used.
- Leaked-password protection remains disabled (Supabase Pro and above feature). Project owner can enable it under Auth → Sign In / Providers → Email if supported, then re-run security advisor. No subscription change or Auth setting changed. Seven moderate ExcelJS transitive dependency advisories remain; high/critical audit gate passed. Explicit disposition required before release.
- Remaining gates: completed browser/Storage regression, real administrator sign-in on user-controlled test/published environment, browser UAT across the commercial, governance and approval actions, accept or close remaining functional and dependency gaps, security hardening, user release approval. No production deployment.


**Browser runner correction:** 47527472076 passed database/snapshot tests but failed Chromium installation on Ubuntu 26.04. Pinned the local browser regression job to Ubuntu 24.04. Latest corrected run: [47527682414](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527682414). Browser/Auth/Storage results still pending; do not authorize release until verified.

## 6. Dependency remediation and browser progress
- **Resolved:** production npm audit reports zero vulnerabilities, verified in [47527992514](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527992514). ExcelJS replaced with JSZip native XLSX generation; independent workbook reader, export tests, typecheck and build passed [47527992500](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527992500). Previous seven moderate findings are superseded by this audit.
- **Partial:** [47527682414](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47527682414) verified real disposable Auth and API scope, migration replay/snapshot regression and browser login/Administration. Duplicate UI label assertion failed; corrected test selector. [47528023971](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528023971) is the corrected integrated browser run; no complete browser/Storage pass yet.
- **Manual gate:** [PMO Auth Email settings](https://supabase.com/dashboard/project/oihawkpbtgqxxliaamxs/auth/providers?provider=Email) — enable leaked-password protection if plan supports it. [Supabase password security documentation](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection) confirms Pro and higher. No management API permission to change this setting in connected tools, no subscription change. Verify new advisor result before release. Real administrator UAT and wider functional scope remain outstanding.

## Integrated regression passed; password-security exception deferred — 5 December 2026

- Verified isolated release-validation run [47528023971](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47528023971): both jobs completed successfully. Log explicitly contains MULTI_TRANSACTION_SNAPSHOT_REGRESSION_PASSED, REAL_AUTH_AND_API_SCOPE_PASSED, BROWSER_ADMIN_EXPORT_AND_DOCUMENT_TRANSFER_PASSED, and BROWSER_DEACTIVATION_AND_STALE_JWT_PASSED. This validates clean migration replay, snapshot lineage/finalization, catalog and rollback checks, real synthetic local password sign-ins, browser administration and export downloads, document upload/finalization/download byte equality, document classification and outsider access denial, overwrite denial, viewer deactivation and stale JWT denial. Dependency audit passed at moderate threshold with zero reported vulnerabilities from prior verified dependency audit. The browser run used only disposable local environment and synthetic accounts; real administrator browser sign-in and wider functional UAT remain unverified. Cumulative database checks remain 239 distinct checks, with isolated browser regression separately verified.
- Product owner explicitly instructed to skip enabling Supabase leaked-password protection. Record as deferred security exception, not remediation: one Auth warning remains, no settings/subscription change, no assumption that protection is enabled. Recommend strong unique passwords and MFA where available, and reassess before broader use. No automatic expiry or broader risk waiver inferred.
- Technical release-validation suite is green. Prepare release candidate for user-controlled acceptance; production publication remains explicitly excluded. Real administrator sign-in, broader commercial/governance/workflow UAT and acceptance of documented remaining functional limitations remain outstanding; no claim that entire PRD is complete. No production deployment or Staff Time & Performance changes.

## Release candidate 0.1.0-rc.1 prepared — 5 December 2026
- Compared tested SHA 6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4 (integrated CI 47528023971) with pre-candidate main bf27604c5c9d731b06811a99e1772e6f44bcdefa: four commits changed only two checkpoint/readiness documents. Latest frontend CI 47528559912 passed. Rechecked dedicated PMO database: 139 migration records, one active administrator, one published effective lifecycle/reporting/CR version each, zero projects/cycles/enabled notification rules; one deferred password-protection WARN and one private formula-template INFO.
- Added [release candidate notes](RELEASE_CANDIDATE_0.1.0_RC1.md) and [UAT checklist](UAT_0.1.0_RC1.md), 28 cases (P0/P1) with expected results and all pending actual owner sign-off. Runbook includes immutable tested code reference, scope limitations, environment/key safety, existing DB migration warning, operator backup/recovery, rollback and release sign-off. README updated to supersede November status. Candidate version label chosen 0.1.0-rc.1; package remains 0.1.0. No application or database changes. Technical validation passed; UAT and production approval pending. No publishing/deployment.
