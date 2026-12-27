# The ruleset is bundled with TFLint, so `tflint --init` is not needed
plugin "terraform" {
  enabled = true
  preset  = "all"
}

# Files are split by Grafana Cloud product, so there is no main.tf or outputs.tf
rule "terraform_standard_module_structure" {
  enabled = false
}
