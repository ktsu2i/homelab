# Keep applied blocks as a record of where each resource came from
import {
  to = cloudflare_r2_bucket.vaultwarden_backup
  id = "${var.account_id}/vaultwarden-backup/default"
}

import {
  to = cloudflare_zero_trust_access_policy.only_me
  id = "${var.account_id}/b29ccbf2-90df-4d35-950f-76be756709d0"
}

import {
  to = cloudflare_zero_trust_access_application.blog_staging
  id = "accounts/${var.account_id}/1866e5f1-0fae-4575-a21b-beaea0b5780e"
}
