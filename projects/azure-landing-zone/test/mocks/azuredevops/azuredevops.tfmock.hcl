mock_data "azuredevops_users" {
  defaults = {
    users = [{
      id             = "55555555-0000-0000-0000-000000000001"
      descriptor     = "aad.x"
      display_name   = "Reviewer"
      mail_address   = "reviewer@example.com"
      origin         = "aad"
      origin_id      = "x"
      principal_name = "reviewer@example.com"
    }]
  }
}

mock_resource "azuredevops_project" {
  defaults = {
    id = "77777777-0000-0000-0000-000000000000"
  }
}

mock_resource "azuredevops_git_repository" {
  defaults = {
    id = "77777777-0000-0000-0000-000000000003"
  }
}

mock_resource "azuredevops_serviceendpoint_azurerm" {
  defaults = {
    id                                   = "77777777-0000-0000-0000-000000000001"
    workload_identity_federation_issuer  = "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000000/v2.0"
    workload_identity_federation_subject = "/eid1/c/pub/t/x/a/y/sc/z"
  }
}

mock_resource "azuredevops_build_definition" {
  defaults = {
    id = "2"
  }
}

mock_resource "azuredevops_environment" {
  defaults = {
    id = "3"
  }
}
