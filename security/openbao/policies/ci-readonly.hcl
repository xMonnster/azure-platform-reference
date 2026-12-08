# GitHub Actions (JWT auth, OIDC token from GitHub) may read deployment config only.
path "kv/data/ci/azure-platform-reference/*" {
  capabilities = ["read"]
}
