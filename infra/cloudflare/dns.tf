locals {
  zone_id = "d85ba71d3b5c0a32ce66c5b2994ac594" # ktsu2i.dev
}

# Google Search Console
resource "cloudflare_dns_record" "google_site_verification" {
  zone_id = local.zone_id
  name    = "ktsu2i.dev"
  type    = "TXT"
  content = "\"google-site-verification=qfTl1KxYOSEgpJ2Werd6Y8ZFKRN--TDg0wc6MQpwMuc\""
  proxied = false
  ttl     = 3600
}
