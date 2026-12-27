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

import {
  to = cloudflare_zero_trust_tunnel_cloudflared.homelab
  id = "${var.account_id}/51026217-3f75-484b-836e-265c26b9657b"
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_config.homelab
  id = "${var.account_id}/51026217-3f75-484b-836e-265c26b9657b"
}

import {
  to = cloudflare_dns_record.blog_staging
  id = "${local.zone_id}/006f6ba29dc18df07dffa009a5615b77"
}

import {
  to = cloudflare_dns_record.blog_production
  id = "${local.zone_id}/17868e6dd624090ac5379b71a0081898"
}

import {
  to = cloudflare_dns_record.google_site_verification
  id = "${local.zone_id}/94dfbd7414874aef2cdfd9550e23217a"
}

import {
  to = cloudflare_web_analytics_site.ktsu2i_dev
  id = "${var.account_id}/44729783c04347dd85259d02809e8687"
}
