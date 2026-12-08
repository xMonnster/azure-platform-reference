output "aks_cluster_name" {
  value = module.aks.cluster_name
}

output "acr_login_server" {
  value = module.aks.acr_login_server
}

output "github_actions_client_id" {
  value = module.github_oidc.client_id
}
