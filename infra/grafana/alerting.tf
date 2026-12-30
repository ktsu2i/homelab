# Alerts on the data Alloy sends. Emails go through the notification policy,
# which is set in the Grafana UI.
locals {
  runbook_url = "https://github.com/ktsu2i/homelab/blob/main/docs/guide/operations.md#監視の通知が来たとき"

  homelab_alerts = [
    {
      name    = "AlloyDataMissing"
      summary = "No metrics from the mini PC. The other homelab alerts do not work until this is fixed"
      # 0 when Alloy sends nothing, or cannot read the kubelet
      expr      = "sum(up{cluster=\"homelab\", job=\"cadvisor\"}) or vector(0)"
      operator  = "lt"
      threshold = 1
      for       = "5m"
      no_data   = "NoData"
      on_error  = "Error"
    },
    {
      name    = "ContainerDown"
      summary = "{{ $labels.container }} was down for more than half of the last 10 minutes"
      # The share of successful scrapes in which the container was running. It
      # also catches crash loops, and has no data while Alloy is down, so only
      # AlloyDataMissing fires then
      expr      = <<-EOT
        (
          sum by (container) (count_over_time(container_memory_working_set_bytes{cluster="homelab", namespace=~"adguard|vaultwarden", container=~"adguard|vaultwarden"}[10m]))
          or label_replace(vector(0), "container", "adguard", "", "")
          or label_replace(vector(0), "container", "vaultwarden", "", "")
        )
        / on() group_left()
        sum(sum_over_time(up{cluster="homelab", job="cadvisor"}[10m]))
      EOT
      operator  = "lt"
      threshold = 0.5
      for       = "2m"
      no_data   = "OK"
      on_error  = "KeepLast"
    },
    {
      name    = "DiskAlmostFull"
      summary = "{{ $labels.device }} on the mini PC is more than 80% full"
      # The kubelet starts deleting unused images at 85%
      expr      = <<-EOT
        max by (device) (
          container_fs_usage_bytes{cluster="homelab", pod="", device=~"/dev/.+"}
          / container_fs_limit_bytes{cluster="homelab", pod="", device=~"/dev/.+"}
        )
      EOT
      operator  = "gt"
      threshold = 0.8
      for       = "15m"
      no_data   = "OK"
      on_error  = "KeepLast"
    },
  ]
}

resource "grafana_folder" "homelab" {
  title = "homelab"
  uid   = "homelab"
}

resource "grafana_rule_group" "homelab" {
  name             = "homelab"
  folder_uid       = grafana_folder.homelab.uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = local.homelab_alerts

    content {
      name           = rule.value.name
      condition      = "B"
      for            = rule.value.for
      no_data_state  = rule.value.no_data
      exec_err_state = rule.value.on_error

      annotations = {
        summary     = rule.value.summary
        runbook_url = local.runbook_url
      }

      data {
        ref_id         = "A"
        datasource_uid = "grafanacloud-prom" # The stack's default Prometheus

        relative_time_range {
          from = 600
          to   = 0
        }

        model = jsonencode({
          refId   = "A"
          expr    = rule.value.expr
          instant = true
          range   = false
        })
      }

      data {
        ref_id         = "B"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "B"
          type       = "threshold"
          expression = "A"
          conditions = [{
            evaluator = {
              type   = rule.value.operator
              params = [rule.value.threshold]
            }
          }]
        })
      }
    }
  }
}
