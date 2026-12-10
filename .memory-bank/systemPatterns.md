---
status: current
last-verified: 2026-12-10
owner: active-agent
source: docs/spec/sql-install-wizard-spec.md
---

# System patterns

## Architecture

Planned (spec Draft 0.6): thin PSU app UI over a testable PowerShell module
with a merge and policy engine, topology validator, template-based package
generator, validators, request tracker with ticket connectors, a publisher
with one adapter per platform, and a data access layer over SQLite.
Delivered as a Universal module. Full rationale lives in the spec.

## Decisions

1. Memory Bank: keep durable project context in `.memory-bank`.
1. Package, not script: generic orchestrator plus per-node `.psd1` data,
   pinned steps, Pester tests, pipeline YAML.
1. Layered configuration: baseline, environment, site, definition, node;
   lock, range, required, forbidden policies evaluated in the module.
1. Custom steps: manifest plus Test and Set script in versioned step modules;
   definitions pin step versions and hashes.
1. Publish only through pull requests, never to a default branch.
1. Universal module delivery (`.universal` folder) from a file share, Azure
   Artifacts, ACR, or a Git checkout copied to `Repository\Modules`. Never PSU
   Git sync or PSU Deployments: the instance holds other content.
1. SQLite on the PSU host behind a data access layer, daily `VACUUM INTO`
   backup; restartable, verified migration to a dedicated SQL Server
   database later (spec rules M1 to M8).
1. Data-driven SQL version list: hide versions past extended support, warn
   within 12 months.
1. HA topologies: standalone, FCI, AG, AG on FCI. Node-local phases run in
   parallel; `Cluster` and `HighAvailability` run once in fixed order.
1. Team silos: every step has an owner team and a mode, `Execute`, `Verify`,
   or `Handoff`, per environment. AD delegation on a SQL OU is preferred;
   handoff is the fallback.
1. Witness order: cloud, then disk only with shared disks, then file share.
   FCI storage: S2D first, iSCSI later. Single AD domain only.
1. Request status comes only from signed read-only check results; schedule,
   ticket callbacks, and Mark done just trigger them. Mark done without a
   result sets `Attested`; the pipeline prerequisites job is the final gate.
1. Verification channels per customer environment (MSP: PSU cannot reach the
   target): direct with the AD module, check-only pipeline run (MSP default),
   outbound relay pulling request IDs, manual signed upload. HMAC per
   environment, package hash, nonce; PSU never sends code.
1. Ticket connectors: ServiceNow, Jira, and generic REST (URL, secret
   reference, payload template, HMAC callback); mapped per customer
   environment and owner team.
1. Service accounts: gMSA default, domain user, and virtual accounts for
   standalone only. LocalSystem and Network Service are never offered.
1. Notification by email (Teams later); no automatic pipeline start in Prod.
1. MSP: pipeline channel is the default, relay where faster feedback is
   needed. Roles scoped per customer. Agents and relays operated by the MSP
   or the customer; keys handed over only through a one-time registration
   token.
1. Module scaffold from the PowerShellUniversal.Plaster `PowerShellUniversalApp`
   template (lowercase `public`, `private`, `dashboards`, `.universal`);
   Sampler wraps it for build, tests, GitVersion, and packaging (plan P1, P7).
