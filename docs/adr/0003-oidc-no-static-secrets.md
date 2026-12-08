# ADR-0003: No static credentials in CI

**Status:** accepted

**Context.** Client secrets stored as GitHub secrets leak, expire unnoticed and are hard to rotate.

**Decision.** GitHub Actions authenticates to Azure with workload identity federation (OIDC) and
to OpenBao with JWT auth. Each federated credential is bound to one repository and one GitHub
environment; RBAC is scoped to one resource group. Pods use Kubernetes auth via External Secrets.

**Consequences.** Nothing to rotate in CI. Trust is defined in code (`modules/github-oidc`,
`security/openbao/setup.sh`) and reviewable. Remaining long-lived secrets (e.g. third-party API
keys) live only in OpenBao and are monitored by `scripts/powershell/Get-ExpiringAppCredentials.ps1`.
