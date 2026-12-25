# Keep applied blocks as a record of where each resource came from
import {
  to = cloudflare_r2_bucket.vaultwarden_backup
  id = "${var.account_id}/vaultwarden-backup/default"
}
