# ADR-0002: GitOps with Argo CD, one ApplicationSet per service

**Status:** accepted

**Context.** Pipelines with `kubectl apply`/`helm upgrade` need cluster credentials in CI and give
no reliable picture of what is actually running.

**Decision.** CI only builds and publishes artifacts. Argo CD pulls desired state from git.
A git-files ApplicationSet creates one Application per `deploy/argocd/envs/<env>/values.yaml`.
`selfHeal` and `prune` are on; prod has a deny sync window during business hours.

**Consequences.** Every deployment is a reviewed commit and a rollback is `git revert`.
Engineers cannot hot-fix with `kubectl edit` (Argo reverts it) - emergency changes also go via PR.
