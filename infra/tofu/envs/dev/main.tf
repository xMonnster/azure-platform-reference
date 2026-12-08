locals {
  name = "platform-${var.environment}-${var.location_short}"
  tags = {
    environment = var.environment
    managed_by  = "opentofu"
    repository  = "azure-platform-reference"
    cost_center = var.cost_center
  }
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "../../modules/network"

  name                = local.name
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = var.address_space
  subnets = {
    aks               = { cidr = cidrsubnet(var.address_space, 4, 0) }
    private-endpoints = { cidr = cidrsubnet(var.address_space, 8, 16), private_endpoints = true }
  }
  tags = local.tags
}

module "aks" {
  source = "../../modules/aks"

  name                     = local.name
  location                 = var.location
  resource_group_name      = azurerm_resource_group.this.name
  subnet_id                = module.network.subnet_ids["aks"]
  admin_group_object_ids   = var.aks_admin_group_object_ids
  api_authorized_ip_ranges = var.api_authorized_ip_ranges
  sku_tier                 = var.environment == "prod" ? "Standard" : "Free"
  user_pool_spot           = var.environment != "prod"
  tags                     = local.tags
}

# CI identity for this environment: may deploy to this RG only, nothing else.
module "github_oidc" {
  source = "../../modules/github-oidc"

  name         = var.environment
  github_owner = var.github_owner
  repository   = "azure-platform-reference"
  subjects     = ["environment:${var.environment}"]
  role_assignments = {
    rg-contributor = { scope = azurerm_resource_group.this.id, role = "Contributor" }
    aks-deployer   = { scope = module.aks.cluster_id, role = "Azure Kubernetes Service RBAC Writer" }
  }
}

resource "azurerm_monitor_action_group" "platform" {
  name                = "ag-${local.name}"
  resource_group_name = azurerm_resource_group.this.name
  short_name          = "platform"

  email_receiver {
    name          = "platform-team"
    email_address = var.alert_email
  }
  tags = local.tags
}

resource "azurerm_consumption_budget_resource_group" "this" {
  name              = "budget-${local.name}"
  resource_group_id = azurerm_resource_group.this.id
  amount            = var.monthly_budget
  time_grain        = "Monthly"

  time_period {
    start_date = "2026-01-01T00:00:00Z"
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 80
    threshold_type = "Forecasted"
    contact_groups = [azurerm_monitor_action_group.platform.id]
  }
}
