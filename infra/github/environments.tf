# Holds the write tokens for Terraform. The secrets themselves are set by hand,
# because their values would end up in the state
resource "github_repository_environment" "terraform_apply" {
  repository        = "homelab"
  environment       = "terraform-apply"
  can_admins_bypass = true

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }

  # Deleting the environment deletes its secrets
  lifecycle {
    prevent_destroy = true
  }
}

# Only main can use the write tokens
resource "github_repository_environment_deployment_policy" "terraform_apply_main" {
  repository     = "homelab"
  environment    = github_repository_environment.terraform_apply.environment
  branch_pattern = "main"

  lifecycle {
    prevent_destroy = true
  }
}
