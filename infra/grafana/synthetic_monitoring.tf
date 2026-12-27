# The free tier allows 100,000 executions a month, and this check uses about
# 89,000: 2 probes, once a minute
resource "grafana_synthetic_monitoring_check" "blog_production" {
  job        = "blog-production"
  target     = "https://ktsu2i.dev"
  enabled    = true
  folder_uid = "grafana-synthetic-monitoring-app" # The app's default folder
  probes     = [3, 14]                            # Tokyo and North California
  frequency  = 60000                              # Milliseconds
  timeout    = 10000                              # Milliseconds

  settings {
    http {
      method             = "GET"
      ip_version         = "V4"
      valid_status_codes = [200]
    }
  }
}

# Emails go through the notification policy, which is set in the Grafana UI
resource "grafana_synthetic_monitoring_check_alerts" "blog_production" {
  check_id = grafana_synthetic_monitoring_check.blog_production.id
  alerts = [
    {
      name        = "ProbeFailedExecutionsTooHigh"
      threshold   = 3 # Of 10 executions in the period
      period      = "5m"
      runbook_url = "https://github.com/ktsu2i/homelab/blob/main/docs/guide/operations.md#監視の通知が来たとき"
    },
  ]
}
