# azure-platform-reference

A reference platform built the way I build infrastructure at work, packaged as a lab:
one small service taken from commit to production on Azure, with the supporting pieces
a platform/DevOps team owns - CI/CD, IaC, GitOps, secrets, identity, observability and runbooks.

Everything here is generic and uses placeholder IDs (`xMonnster`, `example.com`, zero GUIDs).
No employer code or data is included.

> **Showcase mode.** Workflows are set to `workflow_dispatch` (manual) and the OpenTofu code is
> meant to be read, not applied. Applying `infra/` would create billable Azure resources (AKS,
> Log Analytics, ACR). Each workflow notes the triggers it would use in production.

## What is inside

| Area | Path | Highlights |
|---|---|---|
| Service | [`app/`](app) | FastAPI service running synthetic checks against upstream dependencies; Prometheus metrics, JSON logs, liveness kept separate from upstream health, 98% test coverage |
| Container | [`app/Dockerfile`](app/Dockerfile) | Multi-stage build with `uv`, non-root UID 10001, no build tools in the runtime image |
| CI | [`.github/workflows/`](.github/workflows) | Lint/test, reusable build -> Trivy gate -> SBOM -> push -> keyless cosign signing; Helm lint + kubeconform for every environment; deploy into a throwaway kind cluster; actions pinned to commit SHAs |
| IaC | [`infra/tofu/`](infra/tofu) | OpenTofu modules: VNet/NSG, AKS (Entra RBAC, workload identity, Cilium, no local accounts, API IP allow-list, spot user pool for dev), ACR, budget alerts, encrypted remote state |
| CI identity | [`infra/tofu/modules/github-oidc`](infra/tofu/modules/github-oidc) | GitHub -> Azure with OIDC federated credentials scoped to repo + environment. No client secrets anywhere |
| Access as code | [`infra/tofu/identity`](infra/tofu/identity) | Entra ID groups and membership from `groups.yaml`: required owners, naming policy, temporary access with expiry enforced in CI |
| GitOps | [`deploy/`](deploy) | Hardened Helm chart (PDB, HPA, NetworkPolicy, read-only root FS, seccomp, topology spread); Argo CD ApplicationSet + AppProject with RBAC and a prod sync window |
| Secrets | [`security/`](security) | OpenBao policies (templated per namespace), Kubernetes and GitHub JWT auth, External Secrets Operator |
| Observability | [`observability/`](observability) | Prometheus SLO recording rules + multi-window burn-rate alerts **with unit tests** (`promtool test rules`), Grafana dashboard, Loki + Alloy, local compose stack |
| Ops scripts | [`scripts/`](scripts) | PowerShell/Graph: leaver offboarding (`-WhatIf`, JSON audit trail), expiring app secrets report, both with Pester tests. Bash: read-only AKS node triage. Python: CVE prioritisation using CISA KEV + EPSS + asset context |
| Docs | [`docs/`](docs) | Architecture diagram, ADRs, runbooks linked from the alerts |

## How a change flows

```
PR ──> lint, tests, image build, Trivy, SBOM, kind e2e, tofu validate/tflint/trivy, tofu plan comment
merge ──> signed image in GHCR
release ──> PR bumping deploy/argocd/envs/dev ──merge──> Argo CD syncs (git = source of truth)
```

Details: [docs/architecture.md](docs/architecture.md).

## Design decisions

- [ADR-0001 OpenTofu instead of Terraform](docs/adr/0001-opentofu.md)
- [ADR-0002 GitOps with Argo CD](docs/adr/0002-gitops-argocd.md)
- [ADR-0003 No static credentials in CI](docs/adr/0003-oidc-no-static-secrets.md)

## Running parts of it locally (free, nothing in the cloud)

```bash
# service + tests
cd app && uv sync && uv run pytest

# static checks for IaC and Kubernetes manifests (no Azure login needed)
cd infra/tofu/envs/dev && tofu init -backend=false && tofu validate
helm template status-api deploy/helm/status-api -f deploy/argocd/envs/prod/values.yaml | kubeconform -strict -ignore-missing-schemas

# alert rule unit tests
cd observability/prometheus && promtool test rules tests/slo_test.yml

# vulnerability prioritisation on sample data
python3 scripts/python/cve_prioritizer.py scripts/python/sample_findings.csv --offline

# full observability stack (Docker/Podman), then open http://localhost:3000
cd observability && docker compose up -d --build   # remove afterwards: docker compose down -v --rmi local
```

## Background

DevOps engineer working in a regulated insurance environment: Azure, Entra ID, Kubernetes,
GitHub Actions, OpenTofu, OpenBao, Grafana/Loki/Mimir, Cloudflare, vulnerability management.
Earlier experience in IT administration (M365, Intune, AD, networking), which shows in the
identity and endpoint parts of this repo.
