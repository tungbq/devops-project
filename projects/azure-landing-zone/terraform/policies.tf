# Microsoft's built-in policies. Each has its own assignment, so an error message names the rule that was broken
locals {
  locations = distinct(concat([var.location], var.allowed_locations))

  policies = {
    allowed-regions = {
      definition = "e56962a6-4747-49cd-b67b-bf8b01975c4c" # Allowed locations
      message    = "Resources may only be created in: ${join(", ", local.locations)}."
      parameters = { listOfAllowedLocations = local.locations, effect = "Deny" }
    }
    allowed-group-regions = {
      definition = "e765b5de-1225-4ba3-bd56-1ac6695af988" # Allowed locations for resource groups
      message    = "Resource groups may only be created in: ${join(", ", local.locations)}."
      parameters = { listOfAllowedLocations = local.locations, effect = "Deny" }
    }
    # On groups only: Azure creates some resources itself and could not add a tag to them
    tag-project = {
      definition = "96670d01-0a4d-4649-9c89-2d3abc0a5025" # Require a tag on resource groups
      message    = "Resource groups need the tag Project, so that costs have an owner."
      parameters = { tagName = "Project" }
    }
    tag-environment = {
      definition = "96670d01-0a4d-4649-9c89-2d3abc0a5025"
      message    = "Resource groups need the tag Environment."
      parameters = { tagName = "Environment" }
    }
    no-public-ip = {
      definition = "83a86a26-fd1f-447c-b59d-e51f44264114" # Network interfaces should not have public IPs
      message    = "Network cards may not have a public address."
      parameters = {} # always denies
    }
    # The next two only report by default, so Deny is set here
    no-public-storage = {
      definition = "b2982f36-99f2-4db5-8eff-283140c09693" # Storage accounts should disable public network access
      message    = "Storage accounts need public network access off and a private endpoint."
      parameters = { effect = "Deny" }
    }
    no-public-vault = {
      definition = "405c5871-3e91-4644-8a63-58e19d68ff5b" # Azure Key Vault should disable public network access
      message    = "Key vaults need public network access off and a private endpoint."
      parameters = { effect = "Deny" }
    }
  }

  # Microsoft's build agents have no fixed address, so the state storage stays reachable from outside
  exceptions = { no-public-storage = [var.state_resource_group_id] }

  use_management_group = var.management_group_id != null
  subscription_policies = merge([
    for id in local.subscription_ids : {
      for name, policy in local.policies : "${id}/${name}" => merge(policy, { name = name, subscription = id }) if !local.use_management_group
    }
  ]...)
}

resource "azurerm_subscription_policy_assignment" "main" {
  for_each = local.subscription_policies

  name                 = each.value.name
  subscription_id      = "/subscriptions/${each.value.subscription}"
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/${each.value.definition}"
  parameters           = jsonencode({ for key, value in each.value.parameters : key => { value = value } })
  # Azure only accepts exceptions that are inside the subscription
  not_scopes = [for id in lookup(local.exceptions, each.value.name, []) : id if startswith(id, "/subscriptions/${each.value.subscription}/")]

  non_compliance_message {
    content = each.value.message
  }
}

resource "azurerm_management_group_policy_assignment" "main" {
  for_each = { for name, policy in local.policies : name => policy if local.use_management_group }

  name                 = each.key
  management_group_id  = var.management_group_id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/${each.value.definition}"
  parameters           = jsonencode({ for key, value in each.value.parameters : key => { value = value } })
  not_scopes           = lookup(local.exceptions, each.key, [])

  non_compliance_message {
    content = each.value.message
  }
}
