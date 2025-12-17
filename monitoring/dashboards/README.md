# Grafana Dashboards

This directory contains Grafana dashboard JSON files for the streaming platform.

## Available Dashboards

1. **system-overview.json** - Overall system health and metrics
2. **ingest-gateway.json** - Ingest gateway specific metrics
3. **stream-processor.json** - Stream processor metrics and queue depth
4. **cdn-edge-cache.json** - CDN cache performance and hit rates
5. **kubernetes-cluster.json** - Kubernetes cluster metrics

## Importing Dashboards

### Method 1: Via Grafana UI

1. Access Grafana:
   ```bash
   kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80
   ```
2. Open http://localhost:3000
3. Login with `admin` / `admin`
4. Navigate to **Dashboards** → **Import**
5. Click **Upload JSON file**
6. Select dashboard file from this directory
7. Choose **Prometheus** as datasource
8. Click **Import**

### Method 2: Via ConfigMap (Automatic Loading)

```bash
# Create ConfigMap from all dashboard files
kubectl create configmap grafana-dashboards \
  -n monitoring \
  --from-file=monitoring/dashboards/ \
  --dry-run=client -o yaml | kubectl apply -f -

# Grafana will automatically load dashboards from ConfigMap
```

### Method 3: Using Grafana Operator

```yaml
apiVersion: integreatly.org/v1alpha1
kind: GrafanaDashboard
metadata:
  name: streaming-platform-dashboards
  namespace: monitoring
spec:
  json: |
    # Paste dashboard JSON here
```

## Dashboard Features

### System Overview Dashboard
- **Total Requests/sec** across all services
- **Error Rates** by service
- **Pod Count** for each namespace
- **CPU Usage** by namespace
- **Memory Usage** by namespace
- **Response Time P95/P99** for all services

### Ingest Gateway Dashboard
- Active streams counter
- Bytes received rate
- Error breakdown by type
- Processing duration histogram
- Pod status and health
- Request rate and patterns

### Stream Processor Dashboard
- Jobs in queue (real-time)
- Jobs processed by status
- Processing duration P95/P99
- Error rates by type
- Worker thread utilization
- Queue depth over time

### CDN Edge Cache Dashboard
- Cache hit rate percentage
- Requests per second by method
- Response time distribution
- Cache hits vs misses graph
- Active connections gauge
- Content delivery latency

### Kubernetes Cluster Dashboard
- Node CPU usage per node
- Node memory usage per node
- Pod status (Running/Pending/Failed)
- Disk usage per node
- Network I/O rates
- Container resource usage

## Dashboard Variables

All dashboards support these variables:

- **$namespace** - Filter by Kubernetes namespace
- **$pod** - Filter by specific pod
- **$interval** - Query aggregation interval
- **$datasource** - Prometheus datasource selection

## Customization

### Modify Refresh Rate

Edit the dashboard JSON:
```json
"refresh": "10s"  // Change to desired interval
```

### Adjust Time Range

Default is last 6 hours. Change via:
```json
"time": {
  "from": "now-6h",
  "to": "now"
}
```

### Add Custom Panels

1. Edit dashboard in Grafana UI
2. Add panel with custom query
3. Export updated JSON
4. Save to this directory

## Common Prometheus Queries

### Service Availability
```promql
up{job="ingest-gateway"}
```

### Request Rate
```promql
rate(ingest_requests_total[5m])
```

### Error Rate
```promql
rate(ingest_errors_total[5m])
```

### CPU Usage
```promql
rate(container_cpu_usage_seconds_total{namespace="ingest"}[5m])
```

### Memory Usage
```promql
container_memory_usage_bytes{namespace="ingest"}
```

### Cache Hit Rate
```promql
rate(cdn_cache_hits_total[5m]) / 
(rate(cdn_cache_hits_total[5m]) + rate(cdn_cache_misses_total[5m]))
```

## Troubleshooting

### Dashboard Not Loading

1. Check Grafana logs:
   ```bash
   kubectl logs -n monitoring deployment/prometheus-grafana
   ```

2. Verify datasource configuration:
   - Go to Configuration → Data Sources
   - Test Prometheus connection

### No Data Showing

1. Verify Prometheus is scraping:
   ```bash
   kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090
   ```
   Open http://localhost:9090/targets

2. Check ServiceMonitors are created:
   ```bash
   kubectl get servicemonitors -n monitoring
   ```

### Metrics Missing

1. Check if services expose `/metrics`:
   ```bash
   kubectl exec -n ingest deployment/ingest-gateway -- \
     curl http://localhost:8080/metrics
   ```

## Dashboard Maintenance

### Backup Dashboards

```bash
# Export all dashboards
for dashboard in monitoring/dashboards/*.json; do
  echo "Backing up $dashboard"
  cp "$dashboard" "backup-$(date +%Y%m%d)/"
done
```

### Update Dashboards

1. Make changes in Grafana UI
2. Export dashboard JSON
3. Replace file in this directory
4. Commit to git

## Best Practices

1. **Use Variables** - Make dashboards reusable across environments
2. **Meaningful Names** - Clear panel titles and descriptions
3. **Appropriate Thresholds** - Set warning/critical levels
4. **Consistent Layout** - Similar dashboards should look similar
5. **Documentation** - Add panel descriptions for complex queries
6. **Version Control** - Always commit dashboard changes

## Resources

- [Grafana Documentation](https://grafana.com/docs/)
- [Prometheus Query Language](https://prometheus.io/docs/prometheus/latest/querying/basics/)
- [Dashboard Best Practices](https://grafana.com/docs/grafana/latest/best-practices/)

## Support

For issues with dashboards:
1. Check Grafana logs
2. Verify Prometheus queries in Prometheus UI
3. Review ServiceMonitor configurations
4. Open GitHub issue with dashboard export and error details