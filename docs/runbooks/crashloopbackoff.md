# Runbook: Pod in CrashLoopBackOff

1. **What changed?** `kubectl -n <ns> rollout history deploy/<name>` and Argo CD history.
   A crash right after a sync -> revert the PR first, investigate second.
2. **Why does it exit?**
   ```bash
   kubectl -n <ns> describe pod <pod>          # Last State: reason / exit code
   kubectl -n <ns> logs <pod> --previous       # logs of the crashed container
   ```
   | Exit code / reason | Usually |
   |---|---|
   | `OOMKilled` / 137 | memory limit too low or a leak - check `container_memory_working_set_bytes` |
   | 1 + stack trace | config/secret missing - check the ExternalSecret status: `kubectl get externalsecret -n <ns>` |
   | Liveness probe failed | probe hits a dependency or too-short timeout - liveness must not depend on upstreams |
   | `CreateContainerConfigError` | referenced Secret/ConfigMap does not exist |
3. **Do not** `kubectl edit` the deployment on an Argo-managed cluster - selfHeal reverts it. Fix via PR.
