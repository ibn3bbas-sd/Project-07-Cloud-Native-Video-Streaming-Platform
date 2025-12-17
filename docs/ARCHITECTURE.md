# Architecture Documentation

## System Overview

The Cloud-Native Video Streaming Platform is a microservices-based architecture designed for high availability, scalability, and resilience. The system processes live video streams, transcodes them, and delivers content to end users through a CDN-like edge cache.

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                        External Users                            │
└────────────────────────┬────────────────────────────────────────┘
                         │ HTTPS (TLS)
                         ▼
┌─────────────────────────────────────────────────────────────────┐
│                    Ingress Controller                            │
│              (NGINX + cert-manager + TLS)                        │
└────────────────────────┬────────────────────────────────────────┘
                         │
         ┌───────────────┼───────────────┐
         │               │               │
         ▼               ▼               ▼
┌────────────┐  ┌────────────────┐  ┌────────────┐
│   Ingest   │  │    Processor   │  │    CDN     │
│  Gateway   │◄─┤    Service     │  │   Cache    │
│ (Node.js)  │  │      (Go)      │  │  (Python)  │
│            │  │                │  │            │
│  Port 8080 │  │   Port 8081    │  │ Port 8082  │
│            │  │                │  │            │
│ 2-10 pods  │  │   3-15 pods    │  │ 2-20 pods  │
└─────┬──────┘  └────────┬───────┘  └─────┬──────┘
      │                  │                 │
      │         Network Policies           │
      │         (Restricted Access)        │
      │                  │                 │
      └──────────────────┼─────────────────┘
                         │
         ┌───────────────┼───────────────┐
         ▼               ▼               ▼
┌────────────────┐  ┌────────────┐  ┌──────────────┐
│   PostgreSQL   │  │   MinIO    │  │  Prometheus  │
│   (Database)   │  │ (Storage)  │  │  & Grafana   │
│                │  │            │  │ (Monitoring) │
│  StatefulSet   │  │StatefulSet │  │              │
└────────────────┘  └────────────┘  └──────────────┘
```

## Component Architecture

### 1. Ingress Layer

**Component**: NGINX Ingress Controller + cert-manager

**Responsibilities**:
- TLS termination
- SSL certificate management (Let's Encrypt)
- Load balancing across service pods
- Rate limiting
- Request routing to appropriate services

**Configuration**:
- Automatic certificate renewal
- HTTP to HTTPS redirect
- Custom timeout configurations for video streaming

### 2. Live Ingest Gateway (Node.js)

**Namespace**: `ingest`

**Responsibilities**:
- Accept incoming live video streams
- Validate stream metadata
- Store stream data in object storage
- Track active streams in database
- Notify processor service of new streams

**Technology Stack**:
- Node.js with Express
- PostgreSQL client for database access
- AWS SDK for S3/MinIO integration
- Prometheus client for metrics

**Scaling Strategy**:
- HPA: 2-10 replicas
- CPU target: 70%
- Memory target: 80%

**Health Checks**:
- **Liveness**: Basic service availability
- **Readiness**: Database + Processor connectivity

**Custom Metrics**:
- `ingest_streams_active`: Number of active streams
- `ingest_bytes_received_total`: Total bytes ingested
- `ingest_errors_total`: Error counter by type
- `ingest_processing_duration_seconds`: Processing time histogram

### 3. Stream Processor (Go)

**Namespace**: `processor`

**Responsibilities**:
- Process transcoding jobs
- Queue management
- Video processing and transformation
- Update job status in database

**Technology Stack**:
- Go (Golang)
- PostgreSQL driver
- Gorilla Mux for routing
- Prometheus client

**Scaling Strategy**:
- HPA: 3-15 replicas
- CPU target: 75%
- Memory target: 85%
- Handles compute-intensive operations

**Health Checks**:
- **Liveness**: Service heartbeat
- **Readiness**: Database connectivity

**Custom Metrics**:
- `processor_jobs_queued`: Queue size
- `processor_jobs_processed_total`: Jobs completed (by status)
- `processor_processing_duration_seconds`: Job processing time
- `processor_errors_total`: Error counter by type

### 4. CDN Edge Cache (Python)

**Namespace**: `cdn`

**Responsibilities**:
- Serve video content to end users
- Cache frequently accessed content
- Generate pre-signed S3 URLs
- Handle video segment delivery
- Track cache hit/miss rates

**Technology Stack**:
- Python with Flask
- PostgreSQL connection pooling
- Boto3 for S3 access
- In-memory LRU caching
- Prometheus client

**Scaling Strategy**:
- HPA: 2-20 replicas
- CPU target: 60%
- Memory target: 75%
- Aggressive scaling for traffic spikes

**Health Checks**:
- **Liveness**: Basic availability
- **Readiness**: Database + S3 connectivity

**Custom Metrics**:
- `cdn_cache_hits_total`: Cache hits
- `cdn_cache_misses_total`: Cache misses
- `cdn_requests_total`: Total requests served
- `cdn_request_duration_seconds`: Response time
- `cdn_errors_total`: Error counter by type

### 5. PostgreSQL Database

**Namespace**: `database`

**Purpose**: Persistent metadata storage

**Schema**:

```sql
-- Streams table
CREATE TABLE streams (
    id SERIAL PRIMARY KEY,
    stream_id VARCHAR(255) UNIQUE NOT NULL,
    metadata JSONB,
    status VARCHAR(50) NOT NULL,
    bytes_received BIGINT DEFAULT 0,
    created_at TIMESTAMP NOT NULL,
    updated_at TIMESTAMP NOT NULL
);

-- Processing jobs table
CREATE TABLE processing_jobs (
    id SERIAL PRIMARY KEY,
    stream_id VARCHAR(255) NOT NULL,
    type VARCHAR(50) NOT NULL,
    priority VARCHAR(20) NOT NULL,
    status VARCHAR(50) NOT NULL,
    created_at TIMESTAMP NOT NULL,
    updated_at TIMESTAMP NOT NULL,
    FOREIGN KEY (stream_id) REFERENCES streams(stream_id)
);
```

**Configuration**:
- StatefulSet with 1 replica
- Persistent volume: 20Gi
- Connection pooling: 20 max connections per service
- Automatic backups (recommended in production)

### 6. MinIO Object Storage

**Namespace**: `storage`

**Purpose**: Video file storage

**Configuration**:
- StatefulSet with 1 replica
- Persistent volume: 100Gi
- Bucket: `video-streams`
- Pre-signed URL generation for secure access

**Access Pattern**:
- Ingest Gateway: Write video chunks
- Processor: Read for transcoding
- CDN Cache: Read for serving content

### 7. Monitoring Stack

**Namespace**: `monitoring`

**Components**:
- **Prometheus**: Metrics collection and storage
- **Grafana**: Visualization and dashboards
- **AlertManager**: Alert routing and notifications

**Metrics Collection**:
- Service metrics via `/metrics` endpoints
- Kubernetes metrics via kube-state-metrics
- Node metrics via node-exporter

**Dashboards**:
1. **System Overview**: Cluster-wide metrics
2. **Ingest Gateway**: Stream ingestion metrics
3. **Stream Processor**: Job processing metrics
4. **CDN Cache**: Cache performance and hit rates
5. **Kubernetes Cluster**: Pod, node, and resource metrics

## Security Architecture

### Network Isolation

**Network Policies**:
- Each namespace has restrictive network policies
- Only required inter-service communication is allowed
- Database and storage are isolated
- Monitoring namespace can scrape all services

**Traffic Flow**:
```
External → Ingress → CDN → Database/Storage
External → Ingress → Ingest → Processor → Database/Storage
Processor ← Ingest
```

### Secrets Management

All sensitive data is stored in Kubernetes Secrets:

1. **Database Credentials**:
   - Username/password
   - Connection strings
   - Replicated to each service namespace

2. **S3/MinIO Credentials**:
   - Access key ID
   - Secret access key
   - Endpoint URLs

3. **Registry Credentials**:
   - Docker registry authentication
   - Per-namespace imagePullSecrets

4. **TLS Certificates**:
   - Managed by cert-manager
   - Automatic renewal
   - Stored in secrets

### Pod Security

**Security Context**:
- Run as non-root user (UID 1001)
- Read-only root filesystem (where possible)
- Drop all capabilities
- No privilege escalation

**RBAC**:
- Minimal service account permissions
- Namespace-scoped access
- No cluster-admin privileges

## Scalability Architecture

### Horizontal Pod Autoscaling

**Metrics-based Scaling**:
- CPU utilization
- Memory utilization
- Custom metrics (queue depth, request rate)

**Scaling Policies**:
- Fast scale-up (30-60 seconds)
- Slow scale-down (5 minutes)
- Prevents flapping

### Pod Disruption Budgets

**Availability Guarantees**:
- Ingest Gateway: Minimum 1 pod available
- Stream Processor: Minimum 2 pods available
- CDN Cache: Minimum 1 pod available

**Benefits**:
- Safe cluster upgrades
- Node maintenance without downtime
- Graceful pod evictions

### Anti-Affinity Rules

**Pod Distribution**:
- Pods spread across multiple nodes
- Prevents single point of failure
- Better resource utilization

## Data Flow

### Stream Ingestion Flow

```
1. Client initiates stream → Ingress (TLS)
2. Ingress routes to → Ingest Gateway
3. Ingest Gateway:
   - Validates stream metadata
   - Stores metadata in PostgreSQL
   - Uploads video chunks to MinIO
   - Creates processing job
4. Ingest Gateway notifies → Stream Processor
5. Stream Processor:
   - Retrieves job from database
   - Processes video (transcoding)
   - Updates job status
   - Stores output to MinIO
```

### Content Delivery Flow

```
1. User requests content → Ingress (TLS)
2. Ingress routes to → CDN Cache
3. CDN Cache:
   - Checks in-memory cache
   - On cache miss:
     * Queries PostgreSQL for metadata
     * Generates pre-signed S3 URL
     * Fetches from MinIO
     * Caches content
   - Returns content to user
```

## Resilience Patterns

### Health Checks

**Liveness Probes**:
- Detect and restart unhealthy pods
- Check service basic functionality
- Fast failure detection

**Readiness Probes**:
- Control traffic routing
- Check dependencies (DB, Storage)
- Prevent cascading failures

### Graceful Shutdown

**SIGTERM Handling**:
1. Receive shutdown signal
2. Stop accepting new requests
3. Complete in-flight requests
4. Close database connections
5. Exit cleanly

**Timeout**: 30 seconds

### Retry Logic

**Database Connections**:
- Connection pooling
- Automatic reconnection
- Circuit breaker pattern

**Service-to-Service**:
- Exponential backoff
- Timeout configuration
- Failure propagation control

## Monitoring and Observability

### Metrics

**RED Metrics** (Rate, Errors, Duration):
- Request rate per endpoint
- Error rate by type
- Response duration histograms

**USE Metrics** (Utilization, Saturation, Errors):
- CPU and memory utilization
- Queue depths (saturation)
- Error rates

### Logging

**Structured Logging**:
- JSON format
- Correlation IDs
- Log levels (DEBUG, INFO, WARN, ERROR)

**Centralization** (Recommended):
- ELK Stack (Elasticsearch, Logstash, Kibana)
- Loki + Promtail
- CloudWatch / Stackdriver

### Tracing (Recommended)

**Distributed Tracing**:
- Jaeger or Zipkin
- Request flow visualization
- Performance bottleneck identification

## High Availability

### Service Level Objectives (SLOs)

- **Availability**: 99.9% uptime
- **Latency**: P95 < 200ms, P99 < 500ms
- **Error Rate**: < 0.1%

### Failure Scenarios Handled

1. **Pod Crashes**: Automatic restart by Kubernetes
2. **Node Failures**: Pods rescheduled to healthy nodes
3. **Database Outage**: Services queue requests, readiness fails
4. **Storage Outage**: Graceful degradation, error responses
5. **High Load**: Automatic scaling, load distribution
6. **Network Partition**: Retry logic, circuit breakers

## Deployment Strategy

### Rolling Updates

**Configuration**:
- MaxSurge: 1 pod
- MaxUnavailable: 0 pods
- Zero-downtime deployments

**Process**:
1. Create new pod with updated image
2. Wait for readiness
3. Terminate old pod
4. Repeat until complete

### Rollback

**Automatic Rollback**:
- If readiness fails
- If too many pods fail

**Manual Rollback**:
```bash
kubectl rollout undo deployment <name> -n <namespace>
```

## Cost Optimization

### Resource Requests/Limits

**Right-sizing**:
- Based on actual usage metrics
- Prevents over-provisioning
- Enables efficient bin-packing

### Autoscaling

**Benefits**:
- Scale down during low traffic
- Scale up during peak hours
- Pay only for resources used

### Storage Lifecycle

**Object Storage**:
- Automated cleanup of old streams
- Compression of archived content
- Tiered storage (hot/cold)

## Future Enhancements

1. **Multi-Region Deployment**: Geographic distribution
2. **Canary Deployments**: Gradual rollout with traffic splitting
3. **Blue-Green Deployments**: Zero-downtime major updates
4. **Service Mesh** (Istio/Linkerd): Advanced traffic management
5. **Serverless Components**: Function-based processing
6. **Machine Learning**: Content analysis and recommendations
7. **Advanced Caching**: Redis/Memcached for distributed cache
8. **CDN Integration**: CloudFront, Cloudflare, Akamai