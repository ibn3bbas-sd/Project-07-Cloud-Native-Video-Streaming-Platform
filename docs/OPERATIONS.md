# Operations Guide

Day-to-day operations and maintenance guide for the streaming platform.

## Table of Contents

1. [Daily Operations](#daily-operations)
2. [Monitoring](#monitoring)
3. [Common Tasks](#common-tasks)
4. [Incident Response](#incident-response)
5. [Maintenance](#maintenance)

## Daily Operations

### Morning Checklist

```bash
# 1. Check overall health
kubectl get pods -A

# 2. Check for any alerts
# Open Grafana and check alert status

# 3. Check HPA status
kubectl get hpa -A

# 4. Check recent events
kubectl get events -A --sort-by='.lastTimestamp' | tail -20

# 5. Check resource usage
kubectl top nodes
kubectl top pods -A | sort -k3 -rn | head -10
```

### Health Check Commands

```bash
# Check all services are healthy
./scripts/test-services.sh

# Check metrics endpoints
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl -s http://localhost:8080/metrics | head -20

# Check database
kubectl exec -n database postgres-0 -- \
  psql -U streaming -d streaming_db -c "\dt"

# Check storage
kubectl exec -n storage minio-0 -- \
  mc ls local/video-streams
```

## Monitoring

### Accessing Monitoring Tools

```bash
# Grafana
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80

# Prometheus
kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090

# AlertManager
kubectl port-forward -n monitoring svc/prometheus-alertmanager 9093:9093
```

### Key Metrics to Watch

**Service Health:**
- All pods running and ready
- No crash loops
- Response times < 500ms P99
- Error rate < 1%

**Resource Usage:**
- Node CPU < 80%
- Node Memory < 85%
- Disk usage < 85%

**Application Metrics:**
- Active streams
- Cache hit rate > 70%
- Processing queue < 50 jobs

### Alert Response

**Critical Alerts:**
1. Acknowledge alert in Slack/AlertManager
2. Check pod/service status
3. Review logs for errors
4. Follow runbook procedures
5. Escalate if needed

**Warning Alerts:**
1. Note the alert
2. Monitor for escalation
3. Schedule investigation if persistent

## Common Tasks

### Scaling Services

```bash
# Manual scale
kubectl scale deployment ingest-gateway -n ingest --replicas=5

# Check HPA status
kubectl get hpa -n ingest

# Update HPA limits
kubectl edit hpa ingest-gateway-hpa -n ingest
```

### Viewing Logs

```bash
# Follow logs
kubectl logs -f -n ingest deployment/ingest-gateway

# Last 100 lines
kubectl logs -n ingest deployment/ingest-gateway --tail=100

# Logs from all pods
kubectl logs -n ingest -l app=ingest-gateway --tail=50

# Previous container logs
kubectl logs -n ingest <pod-name> --previous
```

### Restarting Services

```bash
# Rolling restart
kubectl rollout restart deployment ingest-gateway -n ingest

# Watch rollout
kubectl rollout status deployment ingest-gateway -n ingest

# Restart all services
for ns in ingest processor cdn; do
  kubectl rollout restart deployment -n $ns
done
```

### Updating Configuration

```bash
# Update ConfigMap
kubectl edit configmap ingest-gateway-config -n ingest

# Update Secret
kubectl edit secret app-database-secret -n ingest

# Restart pods to pick up changes
kubectl rollout restart deployment ingest-gateway -n ingest
```

## Incident Response

### Service Degradation

1. **Identify affected service:**
   ```bash
   kubectl get pods -A | grep -v Running
   ```

2. **Check logs:**
   ```bash
   kubectl logs -n <namespace> <pod-name> --tail=100
   ```

3. **Check events:**
   ```bash
   kubectl describe pod -n <namespace> <pod-name>
   ```

4. **Common fixes:**
   - Restart: `kubectl rollout restart deployment -n <namespace>`
   - Scale up: `kubectl scale deployment -n <namespace> --replicas=5`
   - Check dependencies: Database, Storage

### Database Issues

```bash
# Check database status
kubectl get pods -n database

# Check database logs
kubectl logs -n database postgres-0

# Test connectivity
kubectl exec -n database postgres-0 -- pg_isready

# Check connections
kubectl exec -n database postgres-0 -- \
  psql -U streaming -c "SELECT count(*) FROM pg_stat_activity;"

# Restart database (last resort)
kubectl delete pod postgres-0 -n database
```

### Storage Issues

```bash
# Check MinIO status
kubectl get pods -n storage

# Check MinIO logs
kubectl logs -n storage minio-0

# Test MinIO
kubectl exec -n storage minio-0 -- \
  curl http://localhost:9000/minio/health/live

# List buckets
kubectl exec -n storage minio-0 -- mc ls local/

# Restart MinIO
kubectl delete pod minio-0 -n storage
```

### High Load Response

```bash
# Check current load
kubectl top pods -A

# Check HPA status
kubectl get hpa -A

# Manual scale if HPA not responding
kubectl scale deployment cdn-edge-cache -n cdn --replicas=10

# Monitor scaling
watch kubectl get pods -n cdn
```

## Maintenance

### Scheduled Maintenance

**Pre-maintenance:**
1. Notify users of maintenance window
2. Backup database
3. Document current state
4. Prepare rollback plan

**During maintenance:**
1. Set PodDisruptionBudgets appropriately
2. Use rolling updates
3. Monitor closely
4. Keep communication channels open

**Post-maintenance:**
1. Verify all services healthy
2. Run smoke tests
3. Monitor for issues
4. Update documentation

### Database Backup

```bash
# Create backup
./tools/backup-database.sh

# List backups
ls -lh backups/

# Restore backup (if needed)
./tools/restore-database.sh backups/streaming_db_20240115_120000.sql.gz
```

### Certificate Renewal

Certificates are automatically renewed by cert-manager. To check:

```bash
# Check certificate status
kubectl get certificate -n cdn

# Check cert-manager logs
kubectl logs -n cert-manager deployment/cert-manager
```

### Dependency Updates

```bash
# Update Helm repositories
helm repo update

# Check for updates
helm list -A

# Update monitoring stack
helm upgrade prometheus prometheus-community/kube-prometheus-stack \
  -n monitoring \
  --values monitoring/values/prometheus-values.yaml
```

### Log Rotation

Logs are automatically managed by Kubernetes. To check log usage:

```bash
# Check disk usage
kubectl exec -n <namespace> <pod-name> -- df -h

# Logs are typically at /var/log/containers/
```

## Performance Tuning

### Database Optimization

```bash
# Check slow queries
kubectl exec -n database postgres-0 -- \
  psql -U streaming -d streaming_db -c \
  "SELECT query, calls, total_time FROM pg_stat_statements ORDER BY total_time DESC LIMIT 10;"

# Run VACUUM
kubectl exec -n database postgres-0 -- \
  psql -U streaming -d streaming_db -c "VACUUM ANALYZE;"
```

### Cache Optimization

```bash
# Check cache stats
kubectl exec -n cdn deployment/cdn-edge-cache -- \
  curl http://localhost:8082/api/v1/cache/stats

# Clear cache if needed
kubectl exec -n cdn deployment/cdn-edge-cache -- \
  curl -X POST http://localhost:8082/api/v1/cache/clear
```

## Security

### Regular Security Tasks

1. **Review access logs**
2. **Check for unauthorized access attempts**
3. **Rotate secrets every 90 days**
4. **Update dependencies for security patches**
5. **Review RBAC permissions**
6. **Scan images for vulnerabilities**

### Audit Logs

```bash
# Check Kubernetes audit logs
kubectl logs -n kube-system -l component=kube-apiserver

# Check application logs for security events
kubectl logs -n ingest deployment/ingest-gateway | grep -i "error\|unauthorized"
```

## Contact Information

**On-Call Rotation:** [Link to schedule]

**Escalation Path:**
1. Team Lead
2. Engineering Manager
3. CTO

**External Services:**
- Registry: your-registry.io
- Monitoring: [Grafana URL]
- Status Page: [Status page URL]

## Additional Resources

- [Architecture Documentation](ARCHITECTURE.md)
- [Deployment Guide](DEPLOYMENT.md)
- [Failure Scenarios](FAILURE_SCENARIOS.md)
- [Runbooks](runbooks/)

---

**Document Version:** 1.0  
**Last Updated:** December 2024  
**Maintainer:** DevOps Team