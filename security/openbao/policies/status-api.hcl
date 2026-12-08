# Least privilege: the app can read only its own secrets, in its own environment.
# Bound to the Kubernetes service account via the kubernetes auth role below.
path "kv/data/apps/status-api/{{identity.entity.aliases.AUTH_ACCESSOR.metadata.service_account_namespace}}/*" {
  capabilities = ["read"]
}

path "kv/metadata/apps/status-api/*" {
  capabilities = ["list"]
}
