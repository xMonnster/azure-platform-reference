terraform {
  required_version = ">= 1.8"
  required_providers {
    azuread = { source = "hashicorp/azuread", version = "~> 3.0" }
  }
}

locals {
  config = yamldecode(file("${path.module}/groups.yaml"))
  groups = local.config.groups

  all_upns = toset(flatten([for g in local.groups : concat(g.owners, g.members)]))

  memberships = merge([
    for gname, g in local.groups : {
      for upn in g.members : "${gname}/${upn}" => { group = gname, upn = upn }
    }
  ]...)
}

data "azuread_user" "this" {
  for_each            = local.all_upns
  user_principal_name = each.value
}

resource "azuread_group" "this" {
  for_each = local.groups

  display_name     = each.key
  description      = each.value.description
  security_enabled = true
  owners           = [for upn in each.value.owners : data.azuread_user.this[upn].object_id]

  # Privileged groups can be assigned to Entra roles and are eligible for PIM.
  assignable_to_role      = try(each.value.privileged, false)
  prevent_duplicate_names = true

  lifecycle {
    precondition {
      condition     = startswith(each.key, "sg-")
      error_message = "Group ${each.key}: security groups must use the sg- prefix."
    }
    precondition {
      condition     = length(each.value.owners) > 0
      error_message = "Group ${each.key}: at least one owner is required."
    }
    precondition {
      condition     = try(timecmp("${each.value.expires}T00:00:00Z", plantimestamp()) > 0, true)
      error_message = "Group ${each.key}: access expired on ${try(each.value.expires, "")} - remove members or extend."
    }
  }
}

resource "azuread_group_member" "this" {
  for_each = local.memberships

  group_object_id  = azuread_group.this[each.value.group].object_id
  member_object_id = data.azuread_user.this[each.value.upn].object_id
}

output "group_object_ids" {
  value = { for k, g in azuread_group.this : k => g.object_id }
}
