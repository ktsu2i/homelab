resource "cloudflare_zero_trust_access_policy" "only_me" {
  account_id = var.account_id
  name       = "only-me"
  decision   = "allow"

  include = [{
    email = { email = var.access_allowed_email }
  }]

  # Cloudflare sets this on every policy; leaving it out shows up as a change
  connection_rules = { rdp = {} }
}

resource "cloudflare_zero_trust_access_application" "blog_staging" {
  account_id       = var.account_id
  name             = "staging"
  type             = "self_hosted"
  session_duration = "24h"

  destinations = [{
    type = "public"
    uri  = "staging.ktsu2i.dev"
  }]

  policies = [{
    id         = cloudflare_zero_trust_access_policy.only_me.id
    precedence = 1
  }]

  app_launcher_visible       = true
  http_only_cookie_attribute = false

  # Without this application, staging is open to everyone
  lifecycle {
    prevent_destroy = true
  }
}
