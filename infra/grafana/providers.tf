# Reads the stack from GRAFANA_URL, the service account token from GRAFANA_AUTH
# and the Synthetic Monitoring token from GRAFANA_SM_ACCESS_TOKEN
provider "grafana" {
  sm_url = "https://synthetic-monitoring-api-ap-northeast-0.grafana.net"
}
