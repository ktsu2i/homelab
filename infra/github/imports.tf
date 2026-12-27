# Keep applied blocks as a record of where each resource came from
import {
  to = github_repository_ruleset.main
  id = "homelab:30558437"
}

import {
  to = github_repository_environment.terraform_apply
  id = "homelab:terraform-apply"
}

import {
  to = github_repository_environment_deployment_policy.terraform_apply_main
  id = "homelab:terraform-apply:72806172"
}
