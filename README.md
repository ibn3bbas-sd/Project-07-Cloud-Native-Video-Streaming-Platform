# Cloud-Native Video Streaming Platform

A production-grade Kubernetes-based video streaming platform with comprehensive monitoring, security, and auto-scaling capabilities.

## 🏗️ Architecture Overview

This project implements a complete cloud-native video streaming platform consisting of:

- **Live Ingest Gateway** (Node.js) - Handles incoming video streams
- **Stream Processor** (Go) - Processes and transcodes video streams
- **CDN Edge Cache** (Python) - Delivers content to end users
- **PostgreSQL Database** - Metadata and user management
- **MinIO Object Storage** - Video file storage

### Key Features

✅ **High Availability**: Multi-replica deployments with pod disruption budgets  
✅ **Auto-Scaling**: HPA based on CPU, memory, and custom metrics  
✅ **Security**: Network policies, TLS encryption, secrets management  
✅ **Monitoring**: Prometheus, Grafana, AlertManager with Slack integration  
✅ **Resilience**: Health probes, automatic recovery, failure simulation  

## 📋 Prerequisites

- Kubernetes cluster (v1.24+) - Minikube, Kind, or cloud provider
- kubectl (v1.24+)
- Docker (v20.10+)
- Helm (v3.10+)
- Domain name (for TLS certificates)

## 🚀 Quick Start

### 1. Clone the Repository

```bash
git clone https://github.com/ibn3bbas-sd/Project-07-Cloud-Native-Video-Streaming-Platform.git
cd Project-07-Cloud-Native-Video-Streaming-Platform
```

### 2. Setup Environment

```bash
# Make scripts executable
chmod +x scripts/*.sh

# Run the complete setup
./scripts/setup-all.sh
```

### 3. Verify Deployment

```bash
# Check all pods are running
kubectl get pods -A

# Access Grafana dashboard
kubectl port-forward -n monitoring svc/grafana 3000:80
# Open: http://localhost:3000 (admin/admin)

# Access the application
kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082
# Open: http://localhost:8082
```

## 📁 Project Structure

```
.
├── README.md
├── docs/
│   ├── ARCHITECTURE.md          # Detailed architecture explanation
│   ├── DEPLOYMENT.md            # Step-by-step deployment guide
│   ├── FAILURE_SCENARIOS.md     # Failure testing documentation
│   ├── LESSONS_LEARNED.md       # Best practices and insights
│   ├── OPERATIONS.md            # Operations guide
│   ├── images/                  # Architecture and design images
│   └── videos/                  # Video tutorials
│       └── 01-build docker images and pushed to docker registry.mp4
├── k8s/
│   ├── configmaps/              # Configuration maps
│   │   └── configmaps.yaml
│   ├── deployments/             # Service deployments
│   │   ├── cdn-edge-cache-deployment.yaml
│   │   ├── ingest-gateway-deployment.yaml
│   │   └── stream-processor-deployment.yaml
│   ├── hpa/                     # Horizontal Pod Autoscalers
│   │   ├── cdn-edge-cache-hpa.yaml
│   │   ├── ingest-gateway-hpa.yaml
│   │   └── stream-processor-hpa.yaml
│   ├── ingress/                 # Ingress configurations
│   │   ├── cert-manager-issuer.yaml
│   │   └── ingress.yaml
│   ├── monitoring/              # Monitoring configurations
│   │   ├── prometheus-rules.yaml
│   │   ├── README.md
│   │   └── servicemonitors.yaml
│   ├── namespaces/              # Namespace definitions
│   │   └── namespaces.yaml
│   ├── network-policies/        # Network security rules
│   │   ├── cdn-network-policy.yaml
│   │   ├── database-network-policy.yaml
│   │   ├── ingest-network-policy.yaml
│   │   ├── processor-network-policy.yaml
│   │   └── storage-network-policy.yaml
│   ├── pdb/                     # Pod Disruption Budgets
│   │   ├── cdn-edge-cache-pdb.yaml
│   │   ├── ingest-gateway-pdb.yaml
│   │   └── stream-processor-pdb.yaml
│   ├── secrets/                 # Secret templates
│   │   ├── app-secrets.yaml.example
│   │   ├── database-secret.yaml.example
│   │   ├── README.md
│   │   └── s3-secret.yaml.example
│   ├── services/                # Service definitions
│   │   ├── cdn-edge-cache-service.yaml
│   │   ├── ingest-gateway-service.yaml
│   │   ├── minio-service.yaml
│   │   ├── postgres-service.yaml
│   │   └── stream-processor-service.yaml
│   └── storage/                 # Persistent volumes and claims
│       ├── minio-init-job.yaml
│       ├── minio-statefulset.yaml
│       └── postgres-statefulset.yaml
├── monitoring/
│   ├── alerts/                  # Prometheus alert rules
│   │   ├── custom-alerts.yaml
│   │   ├── infrastructure-alerts.yaml
│   │   └── service-alerts.yaml
│   ├── dashboards/              # Grafana dashboard JSON
│   │   ├── cdn-edge-cache.json
│   │   ├── ingest-gateway.json
│   │   ├── kubernetes-cluster.json
│   │   ├── README.md
│   │   ├── stream-processor.json
│   │   └── system-overview.json
│   └── values/                  # Helm values for monitoring
│       └── prometheus-values.yaml
├── services/
│   ├── cdn-edge-cache/          # Python service
│   │   ├── .dockerignore
│   │   ├── app.py
│   │   ├── Dockerfile
│   │   └── requirements.txt
│   ├── ingest-gateway/          # Node.js service
│   │   ├── .dockerignore
│   │   ├── Dockerfile
│   │   ├── node_modules/
│   │   ├── package-lock.json
│   │   ├── package.json
│   │   └── src/
│   └── stream-processor/        # Go service
│       ├── .dockerignore
│       ├── Dockerfile
│       ├── go.mod
│       ├── go.sum
│       └── main.go
├── tests/
│   ├── e2e/                    # End-to-end testing scripts
│   │   └── streaming-workflow.sh
│   ├── integration/             # Integration tests
│   │   ├── test_cdn.sh
│   │   ├── test_ingest.sh
│   │   └── test_processor.sh
│   └── load/                    # Load testing scripts
│       ├── load-test-config.yaml
│       └── run-load-test.sh
```

## 🔧 Detailed Setup Instructions

### Step 1: Build Docker Images

```bash
./scripts/build-images.sh
```

This script:
- Builds Docker images for all three services
- Tags images appropriately
- Pushes to your private registry

### Step 2: Create Kubernetes Resources

```bash
./scripts/setup-k8s-resources.sh
```
This script:
- Creates required Kubernetes namespaces
- Applies secrets and storage resources
- Deploys workloads and services
- Configures networking, ingress, and autoscaling policies

### Step 3: Install Monitoring Stack

```bash
./scripts/setup-monitoring.sh
```

This installs:
- Prometheus for metrics collection
- Grafana for visualization
- AlertManager for alerting

### Step 4: Configure Alerts

```bash
# Update AlertManager configuration with your Slack webhook
kubectl create secret generic alertmanager-slack-webhook \
  -n monitoring \
  --from-literal=webhook-url='YOUR_SLACK_WEBHOOK_URL'

# Apply alert rules
kubectl apply -f monitoring/alerts/
```

## 📊 Accessing Services

### Grafana Dashboards

```bash
kubectl port-forward -n monitoring svc/grafana 3000:80
```

Access at: http://localhost:3000  
Default credentials: `admin` / `admin`

Available dashboards:
- System Overview
- Ingest Gateway Metrics
- Stream Processor Metrics
- CDN Edge Cache Metrics
- Kubernetes Cluster Metrics

### Prometheus

```bash
kubectl port-forward -n monitoring svc/prometheus 9090:9090
```

Access at: http://localhost:9090

### Application Services

```bash
# Ingest Gateway
kubectl port-forward -n ingest svc/ingest-gateway 8080:8080

# Stream Processor
kubectl port-forward -n processor svc/stream-processor 8081:8081

# CDN Edge Cache
kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082
```

## 🧪 Failure Scenarios

### Scenario 1: Pod Crash

```bash
./scripts/simulate-failures.sh pod-crash ingest
```

**Expected Behavior:**
- Pod crashes and is detected by liveness probe
- Kubernetes automatically restarts the pod
- Alert is triggered in Slack
- Minimal service disruption due to multiple replicas

### Scenario 2: Database Failure

```bash
./scripts/simulate-failures.sh database-failure
```

**Expected Behavior:**
- Services detect database unavailability
- Readiness probes fail, pods marked unhealthy
- Alerts triggered for database connectivity issues
- Services automatically recover when database returns

### Scenario 3: High Load

```bash
./scripts/simulate-failures.sh high-load cdn
```

**Expected Behavior:**
- HPA detects increased CPU/memory usage
- Additional pods are automatically scaled up
- Load is distributed across pods
- System maintains performance

### Scenario 4: Network Partition

```bash
./scripts/simulate-failures.sh network-partition
```

**Expected Behavior:**
- Network policies isolate affected components
- Services detect network issues
- Kubernetes reschedules affected pods
- Monitoring shows network-related alerts

For detailed failure scenarios and results, see [FAILURE_SCENARIOS.md](docs/FAILURE_SCENARIOS.md)

## 🔒 Security Features

### Network Policies

- Ingest Gateway: Only accepts traffic from CDN and external ingress
- Stream Processor: Only accepts traffic from Ingest Gateway
- CDN Edge Cache: Only accepts traffic from Ingress
- Database: Only accessible from application services

### Secrets Management

All sensitive data is stored in Kubernetes Secrets:
- Database credentials
- S3/MinIO access keys
- TLS certificates
- API keys

### TLS Encryption

- Automatic TLS certificate provisioning via cert-manager
- Let's Encrypt integration for production
- Self-signed certificates for development

## 📈 Monitoring and Metrics

### Custom Metrics

Each service exposes custom metrics:

**Ingest Gateway:**
- `ingest_streams_active`: Number of active ingestion streams
- `ingest_bytes_received`: Total bytes received
- `ingest_errors_total`: Total ingestion errors

**Stream Processor:**
- `processor_jobs_queued`: Number of jobs in queue
- `processor_processing_duration`: Processing time per job
- `processor_errors_total`: Total processing errors

**CDN Edge Cache:**
- `cdn_cache_hits`: Number of cache hits
- `cdn_cache_misses`: Number of cache misses
- `cdn_requests_total`: Total requests served

### Alert Rules

- High CPU usage (>80%)
- High memory usage (>85%)
- Pod crash loops
- Service unavailability
- Database connection failures
- High error rates

## 🔄 Auto-Scaling Configuration

### Horizontal Pod Autoscaler (HPA)

| Service | Min Pods | Max Pods | Target CPU | Target Memory |
|---------|----------|----------|------------|---------------|
| Ingest Gateway | 2 | 10 | 70% | 80% |
| Stream Processor | 3 | 15 | 75% | 85% |
| CDN Edge Cache | 2 | 20 | 60% | 75% |

### Pod Disruption Budgets (PDB)

Ensures minimum availability during updates:
- Ingest Gateway: Min 1 available
- Stream Processor: Min 2 available
- CDN Edge Cache: Min 1 available

## 🧹 Cleanup

To remove all resources:

```bash
./scripts/cleanup.sh
```

## 📚 Additional Documentation

- [Architecture Details](docs/ARCHITECTURE.md)
- [Deployment Guide](docs/DEPLOYMENT.md)
- [Failure Scenarios](docs/FAILURE_SCENARIOS.md)
- [Lessons Learned](docs/LESSONS_LEARNED.md)

## 🤝 Contributing

Contributions are welcome! Please read our contributing guidelines before submitting PRs.

## 📝 License

This project is licensed under the MIT License - see the LICENSE file for details.

## 👥 Authors

- Ibn Abbas Mohammed Elhadi - Initial work

## 🙏 Acknowledgments

- Kubernetes community
- Prometheus and Grafana teams
- All contributors to the open-source tools used in this project

## 📞 Support

For issues and questions:
- Open an issue on GitHub
- Contact: ibn3bbas.mo7ammed.elhadi@gmail.com

---

**Note:** This is a demonstration project for educational purposes. For production use, additional security hardening and testing are recommended.
