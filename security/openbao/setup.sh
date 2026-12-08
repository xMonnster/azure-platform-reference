#!/usr/bin/env bash
# Configure OpenBao for the platform lab. Idempotent; review before running against a real server.
#   export BAO_ADDR=https://openbao.example.com   (token from `bao login -method=oidc`)
#   ./setup.sh <kube-context>
set -euo pipefail
CTX="${1:?usage: $0 <kube-context>}"
bao() { command bao "$@"; }

# 1. KV v2 for application secrets
bao secrets list -format=json | jq -e '."kv/"' >/dev/null || bao secrets enable -path=kv kv-v2

# 2. Kubernetes auth - pods authenticate with their service account token (no static secrets)
bao auth list -format=json | jq -e '."kubernetes/"' >/dev/null || bao auth enable kubernetes
bao write auth/kubernetes/config \
  kubernetes_host="$(kubectl --context "$CTX" config view --minify -o jsonpath='{.clusters[0].cluster.server}')"

# Policy templating needs the mount accessor
ACCESSOR=$(bao auth list -format=json | jq -r '."kubernetes/".accessor')
sed "s/AUTH_ACCESSOR/${ACCESSOR}/" "$(dirname "$0")/policies/status-api.hcl" | bao policy write status-api -
bao policy write ci-readonly "$(dirname "$0")/policies/ci-readonly.hcl"

bao write auth/kubernetes/role/status-api \
  bound_service_account_names=external-secrets \
  bound_service_account_namespaces='status-api-*' \
  policies=status-api ttl=15m

# 3. JWT auth for GitHub Actions - trust only this repo's main branch / environments
bao auth list -format=json | jq -e '."jwt-github/"' >/dev/null || bao auth enable -path=jwt-github jwt
bao write auth/jwt-github/config \
  oidc_discovery_url=https://token.actions.githubusercontent.com bound_issuer=https://token.actions.githubusercontent.com
bao write auth/jwt-github/role/azure-platform-reference - <<JSON
{
  "role_type": "jwt",
  "user_claim": "repository",
  "bound_audiences": ["openbao"],
  "bound_claims_type": "glob",
  "bound_claims": { "sub": "repo:xMonnster/azure-platform-reference:environment:*" },
  "policies": ["ci-readonly"],
  "ttl": "10m"
}
JSON
echo "OpenBao configured."
