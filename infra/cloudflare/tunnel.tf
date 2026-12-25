resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id = var.account_id
  name       = "homelab"
  config_src = "cloudflare"

  # Recreating the tunnel invalidates the token that cloudflared uses
  lifecycle {
    prevent_destroy = true
  }
}

# One resource holds every hostname: a hostname missing here goes offline
resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id

  config = {
    ingress = [
      {
        hostname = "staging.ktsu2i.dev"
        service  = "http://blog.blog-staging.svc.cluster.local:80"
      },
      {
        hostname = "ktsu2i.dev"
        service  = "http://blog.blog-production.svc.cluster.local:80"
      },
      # The last rule must match everything
      {
        service = "http_status:404"
      },
    ]
  }
}

resource "cloudflare_dns_record" "blog_staging" {
  zone_id = local.zone_id
  name    = "staging.ktsu2i.dev"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1 # Auto
}

resource "cloudflare_dns_record" "blog_production" {
  zone_id = local.zone_id
  name    = "ktsu2i.dev"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1 # Auto
}
