# Creates everything against the mock, so that values that only exist after apply are covered too
mock_provider "azurerm" {
  source = "../test/mocks/azurerm"
}
mock_provider "azurerm" {
  alias  = "workload"
  source = "../test/mocks/azurerm"
}

variables {
  name                     = "lz"
  location                 = "southeastasia"
  platform_subscription_id = "00000000-0000-0000-0000-00000000000a"
  state_resource_group_id  = "/subscriptions/00000000-0000-0000-0000-00000000000a/resourceGroups/rg-lz-state"
  alert_email              = "team@example.com"
  pipeline_principal_ids   = { plan = "11111111-0000-0000-0000-000000000001", apply = "11111111-0000-0000-0000-000000000002" }
  group_ids = {
    platform = "44444444-0000-0000-0000-000000000001"
    security = "44444444-0000-0000-0000-000000000002"
    teams    = { app = "44444444-0000-0000-0000-000000000003" }
  }
}

run "verify_gets_what_it_needs" {
  command = apply

  assert {
    condition = (
      keys(output.expected) == keys(jsondecode(file("${path.module}/../test/expected.json"))) &&
      keys(output.expected.spokes["app"]) == keys(jsondecode(file("${path.module}/../test/expected.json")).spokes.app) &&
      output.expected.policies == tolist(jsondecode(file("${path.module}/../test/expected.json")).policies)
    )
    error_message = "verify.sh is tested with test/expected.json, which must look like the real output"
  }
  assert {
    condition     = length(output.expected.spokes["app"].key_vault_name) <= 24
    error_message = "Azure allows 24 characters for the name of a key vault"
  }
}
