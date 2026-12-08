# GitHub Actions -> Azure without any stored secret.
# The workflow requests a short-lived OIDC token from GitHub; Entra ID trusts it only
# for the exact repo + environment (or branch) listed in var.subjects.

resource "azuread_application" "this" {
  display_name = "gh-${var.repository}-${var.name}"
  owners       = var.owners
}

resource "azuread_service_principal" "this" {
  client_id = azuread_application.this.client_id
  owners    = var.owners
}

resource "azuread_application_federated_identity_credential" "this" {
  for_each = toset(var.subjects)

  application_id = azuread_application.this.id
  display_name   = substr(replace(each.value, "/[^a-zA-Z0-9-]/", "-"), 0, 120)
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = "https://token.actions.githubusercontent.com"
  subject        = "repo:${var.github_owner}/${var.repository}:${each.value}"
}

resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azuread_service_principal.this.object_id
}
