output "client_id" {
  description = "Set as AZURE_CLIENT_ID repository/environment variable (not a secret)."
  value       = azuread_application.this.client_id
}

output "object_id" {
  value = azuread_service_principal.this.object_id
}
