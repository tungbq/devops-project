# All four are blocking: without them nothing reaches main, and nothing else is ever applied
locals {
  main_branch = {
    repository_id  = azuredevops_git_repository.main.id
    repository_ref = azuredevops_git_repository.main.default_branch
    match_type     = "Exact"
  }
}

resource "azuredevops_branch_policy_min_reviewers" "main" {
  project_id = azuredevops_project.main.id
  enabled    = true
  blocking   = true

  settings {
    reviewer_count               = 1
    submitter_can_vote           = var.allow_self_approval
    last_pusher_cannot_approve   = !var.allow_self_approval
    on_push_reset_approved_votes = true # an approval counts for the code that was read

    scope {
      repository_id  = local.main_branch.repository_id
      repository_ref = local.main_branch.repository_ref
      match_type     = local.main_branch.match_type
    }
  }
}

resource "azuredevops_branch_policy_build_validation" "main" {
  project_id = azuredevops_project.main.id
  enabled    = true
  blocking   = true

  settings {
    display_name        = "Checks and plan"
    build_definition_id = azuredevops_build_definition.main["deploy"].id
    valid_duration      = 720 # minutes, after that Azure may have changed

    scope {
      repository_id  = local.main_branch.repository_id
      repository_ref = local.main_branch.repository_ref
      match_type     = local.main_branch.match_type
    }
  }
}

resource "azuredevops_branch_policy_comment_resolution" "main" {
  project_id = azuredevops_project.main.id
  enabled    = true
  blocking   = true

  settings {
    scope {
      repository_id  = local.main_branch.repository_id
      repository_ref = local.main_branch.repository_ref
      match_type     = local.main_branch.match_type
    }
  }
}

resource "azuredevops_branch_policy_merge_types" "main" {
  project_id = azuredevops_project.main.id
  enabled    = true
  blocking   = true

  settings {
    allow_squash = true # one change, one commit, easy to undo

    scope {
      repository_id  = local.main_branch.repository_id
      repository_ref = local.main_branch.repository_ref
      match_type     = local.main_branch.match_type
    }
  }
}
