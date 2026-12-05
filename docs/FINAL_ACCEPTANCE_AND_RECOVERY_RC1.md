# Executive PPM | RC1 final acceptance and recovery runbook

**Status:** technical regression passed; owner acceptance and operational recovery gates remain open. Prepared 5 December 2026. This document does not authorize production publishing.

## Verified baseline

- Application revision: `6d6bbf6c7beff0c2c2840aa67c332a3cd2b65df4`. Extended test revision: `f22893d7e26c3bd5085c566c665658a1e5b9e983`.
- [Integrated CI 47535544837](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47535544837): both jobs succeeded, including commercial browser operations, CR, delivery, governance, lifecycle, scope and financial permissions, reporting, notifications, and security/Storage regression.
- Dedicated database project ref: `oihawkpbtgqxxliaamxs`; health ACTIVE_HEALTHY at preflight. No production test records, schema changes or deployments.
- Additional historical presentation/PDF and interrupted upload regression: [run 47536724171](https://github.com/mohmattar-GH/PMO-Dashboard-/actions/runs/47536724171), pending verification at preparation.

## Operator acceptance gates

| Gate | Required evidence | Status |
|---|---|---|
| A01 | Owner signs in with the authorized account on a private acceptance host and opens Administration and Configuration; signs out | Pending |
| A02 | Complete remaining real-browser workflow cases in [UAT checklist](UAT_0.1.0_RC1.md), including actual snapshot function UI, finance role and usability checks; record exceptions | Pending |
| A03 | Confirm correct host, pinned application revision, HTTPS, Auth redirect allowlist and publishable-key-only client build | Pending |
| A04 | Confirm recovery owner, backup mechanism, latest successful backup and retention; approve RPO/RTO | Pending |
| A05 | Restore into an isolated environment; validate schema, records, authentication, access controls, documents and workflow invariants; record measured recovery time | Pending |
| A06 | Explicitly accept or remediate remaining release limitations and password-protection warning | Pending (password warning previously deferred) |
| A07 | Product owner signs release decision; publishing performed by user only | Pending |

Do not collect administrator passwords, keys, backup contents, or real documents in GitHub issues or test artifacts. Use synthetic data in a disposable acceptance environment; no write tests against the dedicated database.

## Backup and restore procedure

1. Inspect the [dedicated project's backups page](https://supabase.com/dashboard/project/oihawkpbtgqxxliaamxs/database/backups). Record actual backup coverage, latest success time, retention, and recovery point. The connected tools do not expose backup inventory; do not infer availability from healthy database status. For an unsupported backup plan, establish scheduled encrypted logical exports and off-site retention before release.
2. Back up database records and Storage object bytes separately. Include the private document bucket, object path/size/hash manifest, migration inventory, function source/version, Auth and redirect settings, scheduled-job configuration and secret inventory (names and approved secure recovery location, never secret values). Protect sensitive backups and segregate access.
3. Establish an authorized, isolated restore destination. Verify that its project reference differs from the dedicated project and Staff Time & Performance. Follow the provider's supported restore-to-new-project or logical restore method. Do not overwrite, reset, restore or change the dedicated project. Do not create billable cloud resources without owner approval.
4. Restore database and separately restore document bytes. Reconcile metadata against the object manifest and test exact file bytes. Reconfigure Auth, Storage, Edge Functions, secrets and schedules as applicable; keep notifications and external integrations disabled until the destination is verified.
5. Validate migration count/hash parity, approved configuration versions, representative project/finance records, RLS/role separation, authenticated browser access, authorized private document downloads, unauthorized denial, immutable finalized snapshot history, and CR/baseline/correction audit records. Where the source has no records, test synthetic records in a disposable environment.
6. Record measured restore duration, recovered data timestamp, discrepancies, and remediation; compare with owner-approved RTO and RPO. A clean migration replay is not a backup restoration. Keep the recovery environment private and retain or dispose of it according to the approved policy.
7. For application rollback, redeploy the prior approved application revision only after verifying schema compatibility. Database rollback requires separate recovery approval; never automatically undo migrations or restore production.

Provider references: [Database backups](https://supabase.com/docs/guides/platform/backups), [Restore to a new project](https://supabase.com/docs/guides/platform/clone-project), [CLI backup/restore](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore). Database backups do not include actual Storage object bytes.

## Recovery evidence (operator completes)

| Field | Value |
|---|---|
| Recovery owner | Not confirmed |
| Latest successful database backup (UTC) | Not verified |
| Database backup mode and retention | Not verified |
| Storage backup manifest and retention | Not verified |
| Approved RPO / RTO | Not set |
| Isolated restore target / rehearsal date | Not established |
| Recovered data point / measured restore time | Not measured |
| Validation evidence and disposition | Pending |

## Release decision

- Product owner: pending
- Business acceptance evidence: pending
- Operational acceptance evidence: pending
- Remaining exceptions: review [candidate limitations](RELEASE_CANDIDATE_0.1.0_RC1.md), with explicit decision for each.
- Release approval: **not granted**.
- Production publishing: **user-controlled; not performed**.
