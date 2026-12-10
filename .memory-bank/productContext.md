---
status: current
last-verified: 2026-12-10
owner: shared
source: docs/spec/sql-install-wizard-spec.md
---

# Product context

## Problem

SQL Server installs are scripted by hand per server and environment, so they
drift, embed environment rules in code, and are hard to review or pipeline.

## Users

- Author (database engineer), Publisher, Step maintainer, Administrator,
  Reader. PSU role mapping: To confirm.

## Core workflows

1. Run the 11-step wizard, save a versioned install definition, generate and
   download a deployment package.
1. Design a WSFC with an FCI or an availability group in wizard step 7.
1. Import a custom step module version from the internal feed.
1. Hand off steps the SQL team lacks rights for (AD, network, cloud) as
   prerequisite requests; the pipeline verifies them before any change.
1. Owner teams see and fulfil their requests; status comes back through
   read-only checks, optionally triggered by ticket system callbacks.
1. Phase 4: publish a package as a pull request; merge triggers the
   definition's pipeline.

## Experience goals

- Policy-locked fields are visible with their source layer.
- A live preview shows the configuration each answer produces.
- No credentials are typed into the wizard; only secret reference names.
