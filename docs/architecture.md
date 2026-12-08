# Architecture

```mermaid
flowchart LR
  dev[Engineer] -->|PR| gh[(GitHub repo)]
  gh -->|app-ci / k8s-e2e / iac| actions[GitHub Actions]
  actions -->|OIDC token, no secrets| entra[Entra ID]
  actions -->|build, scan, sign| ghcr[(GHCR image + SBOM + signature)]
  actions -->|tofu plan comment| gh
  gh -->|merge = deploy| argo[Argo CD ApplicationSet]
  argo -->|Helm| aks[AKS: status-api]
  aks -->|pull| ghcr
  eso[External Secrets Operator] -->|k8s auth| bao[(OpenBao)]
  eso --> aks
  aks -->|/metrics| prom[Prometheus / Mimir]
  aks -->|JSON logs| alloy[Alloy] --> loki[(Loki)]
  prom --> graf[Grafana: SLO dashboard + burn-rate alerts]
  loki --> graf
  tofu[OpenTofu] -->|network, AKS, ACR, budgets| azure[(Azure)]
  tofu -->|groups.yaml| entra
```

## Flow of a change

1. **Code** - PR runs lint + tests, builds the image, Trivy blocks fixable HIGH/CRITICAL CVEs,
   an SBOM is attached, and the chart is deployed into a throwaway kind cluster.
2. **Release** - a `v*` tag pushes a signed image to GHCR and opens a PR that bumps the dev image tag.
3. **Deploy** - merging that PR is the deployment: Argo CD syncs it; `selfHeal` reverts manual drift.
   Prod is promoted the same way, with a sync window blocking automatic changes in business hours.
4. **Infrastructure** - PRs get `tofu plan` as a comment, authenticated with GitHub OIDC
   (federated credential scoped to one repo + environment). State is remote and encrypted.
5. **Access** - `infra/tofu/identity/groups.yaml` is the source of truth for who is in which
   Entra ID group; temporary access has an expiry date that CI enforces.
6. **Operate** - SLO with multi-window burn-rate alerts, a runbook per alert, read-only triage scripts.
