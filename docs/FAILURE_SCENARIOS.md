# Failure Scenarios and Testing

This document provides detailed information about failure scenarios, how to simulate them, and expected system behavior.

## Overview

Testing failure scenarios is crucial for validating the resilience and reliability of the streaming platform. Each scenario is designed to test specific failure modes and recovery mechanisms.

## Scenario 1: Pod Crash

### Description
Simulates an unexpected pod failure, such as an application crash or container termination.

### How to Simulate
```bash
./scripts/simulate-failures.sh pod-crash <service>
# Example: ./scripts/simulate-failures.sh pod-crash ingest
```

### What Happens
1. The script identifies a running pod for the specified service
2. Deletes the pod using `kubectl delete pod`
3. Kubernetes detects the pod termination
4. ReplicaSet controller creates a new pod to maintain desired count
5. New pod starts and undergoes readiness checks
6. Once ready, pod receives traffic

### Expected Behavior

**Immediate Response (0-10 seconds)**:
- Pod status changes to `Terminating`
- Existing connections are gracefully closed
- No new traffic is sent to the terminating pod

**Recovery Phase (10-60 seconds)**:
- New pod is created (status: `Pending`)
- Container image is pulled (if not cached)
- Container starts (status: `Running`)
- Liveness probe checks begin
- Readiness probe checks begin

**Completion (60-120 seconds)**:
- Pod passes readiness checks
- Service starts routing traffic to new pod
- System returns to normal operation

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Pod restart count
kube_pod_container_status_restarts_total{namespace="ingest"}

# Pod readiness
kube_pod_status_ready{namespace="ingest"}

# Service availability
up{job="ingest-gateway"}
```

**Expected Alerts**:
- **PodCrashLooping** (if restart count increases rapidly)
- May trigger temporary **ServiceDown** alert

**Grafana Dashboard**:
- Pod count drops temporarily
- Request latency may spike briefly
- Error rate should remain low due to multiple replicas

### Verification Steps

```bash
# Check pod status
kubectl get pods -n ingest -w

# Check events
kubectl get events -n ingest --sort-by='.lastTimestamp'

# Check service endpoints
kubectl get endpoints -n ingest ingest-gateway

# Test service availability
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl -f http://ingest-gateway:8080/health/readiness
```

### Success Criteria
- ✅ New pod created within 30 seconds
- ✅ No downtime (other replicas handle traffic)
- ✅ Service returns to healthy state
- ✅ No data loss
- ✅ Appropriate alerts triggered

---

## Scenario 2: Database Failure

### Description
Simulates PostgreSQL database unavailability, testing service resilience to data layer failures.

### How to Simulate
```bash
./scripts/simulate-failures.sh database-failure
```

### What Happens
1. Script scales PostgreSQL StatefulSet to 0 replicas
2. Database pod terminates
3. All services lose database connectivity
4. Services detect connection failures
5. Readiness probes fail
6. Pods marked as unhealthy
7. Traffic stops routing to unhealthy pods

### Expected Behavior

**Immediate Impact (0-5 seconds)**:
- Database connection attempts fail
- Services log connection errors
- In-flight database queries fail

**Degradation Phase (5-30 seconds)**:
- Readiness probes fail consecutively
- Pods marked as `Unready`
- Services removed from load balancer
- New requests receive 503 Service Unavailable

**During Outage**:
- Services may queue requests (implementation dependent)
- Cache hits continue to work (CDN service)
- Write operations fail
- Read operations fail

**Recovery Phase (after database restore)**:
- Database pod starts
- Connection pool reconnects
- Readiness probes succeed
- Pods marked as `Ready`
- Traffic resumes

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Database connectivity
up{job="postgres"}

# Service readiness
kube_pod_status_ready{namespace=~"ingest|processor|cdn"}

# Connection errors
ingest_errors_total{error_type="database"}
processor_errors_total{error_type="database"}
cdn_errors_total{error_type="database"}
```

**Expected Alerts**:
- **DatabaseConnectionFailed** (Critical)
- **ServiceDown** (Critical - for all services)
- **HighErrorRate** (Warning)

### Verification Steps

```bash
# Check database status
kubectl get pods -n database
kubectl get statefulset -n database

# Check service readiness
kubectl get pods -n ingest
kubectl get pods -n processor
kubectl get pods -n cdn

# Check readiness probe failures
kubectl describe pod -n ingest <pod-name> | grep -A5 "Readiness"

# Test database connectivity from service
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl http://localhost:8080/health/readiness
```

### Success Criteria
- ✅ All services detect database failure within 10 seconds
- ✅ Readiness probes fail, preventing bad traffic routing
- ✅ Appropriate critical alerts triggered
- ✅ After restoration, services automatically reconnect
- ✅ No manual intervention required for recovery
- ✅ System returns to healthy state within 2 minutes of restoration

---

## Scenario 3: High Load

### Description
Simulates traffic surge to test autoscaling capabilities and load handling.

### How to Simulate
```bash
./scripts/simulate-failures.sh high-load <service>
# Example: ./scripts/simulate-failures.sh high-load cdn
```

### What Happens
1. Script creates a load generator pod
2. Generator sends high-volume requests (50 concurrent, 100 req/s)
3. Service CPU/memory usage increases
4. HPA detects increased resource utilization
5. HPA calculates desired replica count
6. New pods are created
7. Load is distributed across all pods

### Expected Behavior

**Initial Phase (0-30 seconds)**:
- Existing pods handle increased load
- CPU/memory metrics rise
- Response time may increase slightly

**Scaling Phase (30-120 seconds)**:
- HPA detects metrics above target
- Desired replica count increases
- New pods are created and initialized
- Pods pass health checks
- Load balancer adds new endpoints

**Stabilization (120-300 seconds)**:
- Load distributed across all pods
- Per-pod resource usage normalizes
- Response times return to normal
- System operates at higher capacity

**Scale-Down (after load stops)**:
- Load generator stops
- Resource usage decreases
- After stabilization window (5 minutes)
- HPA gradually scales down to minimum

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Pod count
count(kube_pod_info{namespace="cdn"})

# CPU utilization
rate(container_cpu_usage_seconds_total{namespace="cdn"}[5m])

# Memory utilization
container_memory_usage_bytes{namespace="cdn"}

# Request rate
rate(cdn_requests_total[1m])

# Response time
histogram_quantile(0.95, cdn_request_duration_seconds_bucket)
```

**Expected Alerts**:
- **HighCPUUsage** (Warning - temporarily before scaling)
- May trigger **HighMemoryUsage** (Warning)

### HPA Status Monitoring

```bash
# Watch HPA in real-time
kubectl get hpa -n cdn -w

# Example output:
NAME              REFERENCE                  TARGETS    MINPODS   MAXPODS   REPLICAS
cdn-edge-cache    Deployment/cdn-edge-cache  85%/60%    2         20        5
# TARGETS shows: current/target CPU utilization
# REPLICAS increases as load grows
```

### Verification Steps

```bash
# Monitor HPA
kubectl get hpa -n cdn -w

# Monitor pods
kubectl get pods -n cdn -w

# Check metrics
kubectl top pods -n cdn

# View HPA events
kubectl describe hpa cdn-edge-cache-hpa -n cdn

# Check load generator logs
kubectl logs -n cdn load-generator
```

### Success Criteria
- ✅ HPA detects high resource usage within 60 seconds
- ✅ New pods created automatically
- ✅ System scales to handle load
- ✅ Response times remain acceptable (< 500ms P99)
- ✅ No request failures
- ✅ Graceful scale-down after load decreases
- ✅ Resource utilization stays within targets

---

## Scenario 4: Network Partition

### Description
Simulates network connectivity issues between services using NetworkPolicies.

### How to Simulate
```bash
./scripts/simulate-failures.sh network-partition
```

### What Happens
1. Script applies deny-all NetworkPolicy to processor namespace
2. Ingest gateway cannot reach processor service
3. Connection attempts timeout
4. Operations requiring processor access fail
5. Services may mark themselves as unhealthy

### Expected Behavior

**Immediate Impact**:
- Network connections timeout
- Cross-service API calls fail
- Error logs appear in affected services

**Service Response**:
- Ingest gateway readiness may fail (depends on implementation)
- Requests queued or rejected
- Retry logic activates (with exponential backoff)

**After Policy Removal**:
- Connectivity restored immediately
- Connection pools reconnect
- Services resume normal operation

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Connection errors
ingest_errors_total{error_type="connection"}

# Service readiness
kube_pod_status_ready{namespace="ingest"}

# Request failures
rate(ingest_errors_total[1m])
```

**Expected Alerts**:
- **ServiceDown** (for processor if health checks fail)
- **HighErrorRate** (for services attempting connections)

### Verification Steps

```bash
# Check NetworkPolicy
kubectl get networkpolicy -n processor

# Test connectivity
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl -m 5 http://stream-processor.processor.svc.cluster.local:8081/health/liveness

# Check connection timeouts in logs
kubectl logs -n ingest deployment/ingest-gateway | grep -i timeout

# View network policy details
kubectl describe networkpolicy -n processor
```

### Success Criteria
- ✅ Network partition detected within 10 seconds
- ✅ Services handle connectivity failures gracefully
- ✅ No pod crashes
- ✅ Appropriate error logging
- ✅ Immediate recovery after policy removal
- ✅ Alerts triggered for connectivity issues

---

## Scenario 5: Storage Failure

### Description
Simulates object storage (MinIO) unavailability.

### How to Simulate
```bash
./scripts/simulate-failures.sh storage-failure
```

### What Happens
1. MinIO StatefulSet scaled to 0 replicas
2. All S3 operations fail
3. Upload operations fail in ingest gateway
4. Download operations fail in CDN cache
5. Services log storage access errors

### Expected Behavior

**During Outage**:
- New stream uploads fail
- Content retrieval fails (cache misses)
- Cached content continues to serve
- Error counters increase
- Readiness may fail depending on implementation

**After Restoration**:
- Storage becomes available
- New operations succeed
- Services recover automatically
- Error rates normalize

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Storage availability
up{job="minio"}

# Storage errors
ingest_errors_total{error_type="upload"}
cdn_errors_total{error_type="s3"}

# Cache hit ratio (should increase during outage)
rate(cdn_cache_hits_total[5m]) / 
(rate(cdn_cache_hits_total[5m]) + rate(cdn_cache_misses_total[5m]))
```

**Expected Alerts**:
- **StorageUnavailable** (Critical)
- **HighErrorRate** (Warning)

### Verification Steps

```bash
# Check MinIO status
kubectl get pods -n storage
kubectl get statefulset -n storage

# Test S3 access
kubectl exec -n cdn deployment/cdn-edge-cache -- \
  python -c "import boto3; boto3.client('s3', endpoint_url='http://minio.storage.svc.cluster.local:9000').list_buckets()"

# Check error logs
kubectl logs -n ingest deployment/ingest-gateway | grep -i "s3\|storage\|upload"
```

### Success Criteria
- ✅ Storage failure detected within seconds
- ✅ Services handle storage errors gracefully
- ✅ Cached content continues to serve
- ✅ New uploads fail with appropriate errors
- ✅ Automatic recovery after restoration
- ✅ No data corruption

---

## Scenario 6: Resource Exhaustion

### Description
Simulates resource exhaustion (memory/CPU) scenarios.

### How to Simulate
```bash
./scripts/simulate-failures.sh resource-exhaustion
```

### What Happens
1. Memory-intensive workload created
2. Pod consumes allocated resources
3. May trigger OOMKilled if exceeds limits
4. Kubernetes restarts pod if OOMKilled
5. Monitoring shows resource pressure

### Expected Behavior

**Resource Consumption**:
- Pod uses increasing memory/CPU
- Kubernetes enforces resource limits
- If limits exceeded, pod is OOMKilled

**OOMKilled Scenario**:
- Pod terminated by kernel
- Exit code: 137 (SIGKILL)
- Kubernetes restarts pod
- New pod starts fresh

### Monitoring Evidence

**Metrics to Watch**:
```promql
# Memory usage
container_memory_usage_bytes / container_spec_memory_limit_bytes

# OOMKilled events
kube_pod_container_status_last_terminated_reason{reason="OOMKilled"}

# Restart count
kube_pod_container_status_restarts_total
```

**Expected Alerts**:
- **HighMemoryUsage** (Warning)
- **PodCrashLooping** (if repeatedly OOMKilled)

### Verification Steps

```bash
# Monitor resource usage
kubectl top pods -n cdn

# Check for OOMKilled
kubectl describe pod -n cdn memory-hog | grep -i "oom\|killed"

# View pod events
kubectl get events -n cdn --field-selector involvedObject.name=memory-hog
```

### Success Criteria
- ✅ Resource limits enforced
- ✅ OOMKilled pods restarted automatically
- ✅ Other pods unaffected
- ✅ Monitoring captures resource pressure
- ✅ Alerts triggered appropriately

---

## Common Troubleshooting

### Commands for Investigation

```bash
# Pod status and events
kubectl get pods -A
kubectl describe pod <pod-name> -n <namespace>
kubectl get events -n <namespace> --sort-by='.lastTimestamp'

# Logs
kubectl logs <pod-name> -n <namespace>
kubectl logs <pod-name> -n <namespace> --previous  # Previous container

# Resource usage
kubectl top pods -n <namespace>
kubectl top nodes

# Service endpoints
kubectl get endpoints -n <namespace>

# HPA status
kubectl get hpa -A
kubectl describe hpa <hpa-name> -n <namespace>

# Network policies
kubectl get networkpolicies -A
kubectl describe networkpolicy <policy-name> -n <namespace>
```

### Prometheus Queries

```promql
# Service availability
up{job=~"ingest-gateway|stream-processor|cdn-edge-cache"}

# Error rate
rate(ingest_errors_total[5m])

# Request latency P95
histogram_quantile(0.95, rate(ingest_processing_duration_seconds_bucket[5m]))

# Pod restarts
rate(kube_pod_container_status_restarts_total[15m])

# Memory usage percentage
container_memory_usage_bytes / container_spec_memory_limit_bytes * 100
```

## Test Matrix

| Scenario | Duration | Expected Alerts | Recovery Time | Automation |
|----------|----------|-----------------|---------------|------------|
| Pod Crash | 2-3 min | PodCrashLooping | < 2 min | ✅ Automatic |
| Database Failure | 5-10 min | DatabaseConnectionFailed, ServiceDown | < 2 min | ✅ Automatic |
| High Load | 5-10 min | HighCPUUsage (temporary) | N/A | ✅ Automatic |
| Network Partition | 2-5 min | ServiceDown | Immediate | ✅ Automatic |
| Storage Failure | 5-10 min | StorageUnavailable | < 2 min | ✅ Automatic |
| Resource Exhaustion | 2-5 min | HighMemoryUsage | < 1 min | ✅ Automatic |

## Video Documentation

For visual demonstration of these scenarios, refer to:
- `docs/videos/scenario-1-pod-crash.mp4`
- `docs/videos/scenario-2-database-failure.mp4`
- `docs/videos/scenario-3-high-load.mp4`

Each video shows:
1. Initial system state
2. Failure simulation
3. System response
4. Alert triggering
5. Automatic recovery
6. Final healthy state