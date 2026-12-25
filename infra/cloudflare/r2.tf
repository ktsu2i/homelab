resource "cloudflare_r2_bucket" "vaultwarden_backup" {
  account_id = var.account_id
  name       = "vaultwarden-backup"

  # Holds the Vaultwarden backups
  lifecycle {
    prevent_destroy = true
  }
}
