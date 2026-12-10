---
status: current
last-verified: 2026-12-10
owner: shared
source: docs/spec/sql-install-wizard-spec.md
---

# Project brief

## Purpose

A PowerShell Universal app with a wizard that generates a versioned SQL Server
deployment package based on dbatools, for standalone, FCI, and AG topologies.
Later phases publish the package to Azure DevOps or GitHub through a pull
request for pipeline deployment.
Source: `docs/spec/sql-install-wizard-spec.md` (Draft 0.6). Product and
module name: `PowerShellUniversal.Apps.SQLDashboard`.

## Scope

- In scope: wizard, environment profiles and policies, built-in and custom
  install steps, package generation and download, later publish and pipeline
  templates.
- Out of scope: running installs from the app, instance inventory or
  monitoring, Linux or container SQL Server in the first release.

## Stakeholders

- Owner: @constantinhager.
- Other stakeholders: To confirm.

## Acceptance criteria

1. See the Acceptance criteria section of the spec; twenty-one criteria,
   Draft 0.6.

## Knowledge areas

- PowerShell Universal
- dbatools
- SQL Server
- Always On availability groups
- Windows Server Failover Clustering
- Azure DevOps
- GitHub Actions
