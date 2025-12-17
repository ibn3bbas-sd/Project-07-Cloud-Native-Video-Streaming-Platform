# Monitoring Setup

This directory contains monitoring configurations for Prometheus, Grafana, and AlertManager.

## Components

- **ServiceMonitors**: Define how Prometheus scrapes metrics
- **PrometheusRules**: Alert rules for various conditions

## Installation

Monitoring is automatically installed by `scripts/setup-monitoring.sh`.

### Manual Installation

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

helm install prometheus prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --values ../monitoring/values/prometheus-values.yaml
```

## Accessing Services

```bash
# Grafana (admin/admin)
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80
# http://localhost:3000

# Prometheus
kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090
# http://localhost:9090

# AlertManager
kubectl port-forward -n monitoring svc/prometheus-alertmanager 9093:9093
# http://localhost:9093
```

## Grafana Dashboards

Import dashboards from `monitoring/dashboards/`:
1. Login to Grafana
2. Go to Dashboards → Import
3. Upload JSON file
4. Select Prometheus datasource

## Configure Slack Alerts

```bash
kubectl create secret generic alertmanager-slack-webhook \
  -n monitoring \
  --from-literal=webhook-url='YOUR_SLACK_WEBHOOK_URL'
```