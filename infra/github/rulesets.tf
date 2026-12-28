resource "github_repository_ruleset" "main" {
  name        = "main"
  repository  = "homelab"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  # Flux pushes the blog's new staging tag to main with its deploy key
  bypass_actors {
    actor_type  = "DeployKey"
    bypass_mode = "always"
  }

  rules {
    deletion         = true
    non_fast_forward = true

    pull_request {
      allowed_merge_methods           = ["merge", "squash", "rebase"]
      required_approving_review_count = 0
    }

    # The contexts are job names. Renaming a job without changing them here
    # blocks every merge, because the old name never reports
    required_status_checks {
      dynamic "required_check" {
        for_each = [
          "arbitre / zizmor",
          "Verify actions.lock",
          "betterleaks / SOPS",
          "Terraform result",
        ]
        content {
          context        = required_check.value
          integration_id = 15368 # GitHub Actions
        }
      }
    }
  }

  # Without this ruleset, anyone with write access can push to main, which applies
  lifecycle {
    prevent_destroy = true
  }
}
