# Runbook: DependencyErrorBudgetFastBurn / SlowBurn

**Meaning.** A dependency checked by status-api fails often enough that the 30-day 99% SLO
will be missed (fast burn: 2% of the monthly budget in 1 hour).

## 1. Confirm (2 min)
- Grafana -> *status-api / SLO*: which `target`? one dependency or all of them?
- All targets failing at once usually means the problem is **status-api or its network**, not the upstreams:
  `kubectl --context <ctx> -n status-api-prod get pods,events`
- Loki: `{container=~".*status-api.*"} | json | healthy="false"` - look at `detail`
  (`ConnectTimeout` = network/DNS/firewall, `HTTP 5xx` = upstream is up but broken).

## 2. Narrow down
| Symptom | Likely cause | Check |
|---|---|---|
| `ConnectTimeout` for one target | DNS, NSG, private endpoint, Cloudflare | `kubectl run -it --rm dbg --image=nicolaka/netshoot -- curl -v <url>` |
| `HTTP 502/503` | upstream deploy / overload | upstream Argo CD app health, its own dashboards |
| Only from one node | node network / CNI | `scripts/bash/aks-node-triage.sh --context <ctx> <node>` |

## 3. Mitigate
- Upstream owned by another team: open an incident with the evidence above, link the dashboard.
- Recent deploy correlates: roll back by reverting the image-bump PR (Argo syncs it).

## 4. After
- If the alert was noise: fix the check or the SLO, not the alert threshold.
- Write a short post-incident note (timeline, impact, action items).
