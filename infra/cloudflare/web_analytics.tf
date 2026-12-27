# Cloudflare adds the beacon to every proxied page in the zone, staging included
resource "cloudflare_web_analytics_site" "ktsu2i_dev" {
  account_id   = var.account_id
  zone_tag     = local.zone_id
  auto_install = true
}
