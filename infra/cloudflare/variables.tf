variable "account_id" {
  description = "Cloudflare account ID"
  type        = string
}

variable "access_allowed_email" {
  description = "Email address allowed to open the staging blog"
  type        = string
  sensitive   = true
}
