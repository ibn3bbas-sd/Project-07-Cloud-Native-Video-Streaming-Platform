# Deployment Guide

Complete step-by-step guide for deploying the Cloud-Native Video Streaming Platform.

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Quick Start](#quick-start)
3. [Manual Deployment](#manual-deployment)
4. [Configuration](#configuration)
5. [Verification](#verification)
6. [Troubleshooting](#troubleshooting)

## Prerequisites

### Required Tools

Install the following tools before proceeding:

```bash
# kubectl (Kubernetes CLI)
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/

# Helm (Package Manager)
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Docker (Container Runtime)
# Follow: https://docs.docker.com/engine/install/

# Optional: k9s (Terminal UI)
curl -sS https://webinstall.dev/k9s | bash
```

### Kubernetes Cluster

You need a running Kubernetes cluster. Options:

**Local Development:**
```bash
# Minikube
minikube start --cpus=4 --memory=8192 --driver=docker

# Kind
kind create cluster --config kind-config.yaml

# Docker Desktop
# Enable Kubernetes in Docker Desktop settings
```

**Cloud Providers:**
- AWS EKS
- Google GKE
- Azure AKS
- DigitalOcean Kubernetes

**Minimum Requirements:**
- Kubernetes v1.24+
- 3 worker nodes (recommended)
- 4 CPU cores per node
- 8GB RAM per node
- 100GB storage

### Verify Cluster Access

```bash
# Check cluster info
kubectl cluster-info

# Check nodes
kubectl get nodes

# Check version
kubectl version --short
```

## Quick Start

### Automated Setup

The fastest way to deploy the entire platform:

```bash
# Clone repository
git clone https://github.com/yourusername/cloud-native-streaming-platform.git
cd cloud-native-streaming-platform

# Make scripts executable
chmod +x scripts/*.sh

# Run complete setup (interactive)
./scripts/setup-all.sh
```

This script will:
1. ✅ Check prerequisites
2. ✅ Create namespaces
3. ✅ Install cert-manager
4. ✅ Install NGINX Ingress
5. ✅ Setup monitoring (Prometheus/Grafana)
6. ✅ Create secrets
7. ✅ Deploy database and storage
8. ✅ Build and push images (optional)
9. ✅ Deploy services
10. ✅ Apply network policies
11. ✅ Configure autoscaling
12. ✅ Setup ingress with TLS

**Estimated Time:** 15-20 minutes

### Quick Test

```bash
# Check all pods are running
kubectl get pods -A

# Port-forward to Grafana
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80

# Open browser to http://localhost:3000
# Login: admin/admin

# Port-forward to CDN service
kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082

# Test API
curl http://localhost:8082/api/v1/streams
```

## Manual Deployment

For a step-by-step manual deployment:

### Step 1: Create Namespaces

```bash
kubectl apply -f k8s/namespaces/namespaces.yaml

# Verify
kubectl get namespaces
```

Expected namespaces:
- `ingest`
- `processor`
- `cdn`
- `database`
- `storage`
- `monitoring`

### Step 2: Install cert-manager

```bash
# Install cert-manager for TLS certificate management
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml

# Wait for cert-manager to be ready
kubectl wait --for=condition=Available --timeout=300s \
  deployment/cert-manager -n cert-manager

kubectl wait --for=condition=Available --timeout=300s \
  deployment/cert-manager-webhook -n cert-manager

# Verify installation
kubectl get pods -n cert-manager
```

### Step 3: Install NGINX Ingress Controller

```bash
# Install NGINX Ingress
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.4/deploy/static/provider/cloud/deploy.yaml

# Wait for ingress controller
kubectl wait --for=condition=Available --timeout=300s \
  deployment/ingress-nginx-controller -n ingress-nginx

# Label namespace for network policies
kubectl label namespace ingress-nginx name=ingress-nginx --overwrite

# Get external IP (cloud) or NodePort (local)
kubectl get svc -n ingress-nginx
```

### Step 4: Setup Monitoring

```bash
# Add Helm repo
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

# Install Prometheus stack
helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --create-namespace \
  --values monitoring/values/prometheus-values.yaml \
  --wait

# Verify installation
kubectl get pods -n monitoring

# Create ServiceMonitors
kubectl apply -f k8s/monitoring/servicemonitors.yaml

# Create PrometheusRules
kubectl apply -f k8s/monitoring/prometheus-rules.yaml
```

### Step 5: Create Secrets

**Important:** Update secret values before applying!

```bash
# Database secret
kubectl create secret generic postgres-secret \
  -n database \
  --from-literal=POSTGRES_USER=streaming \
  --from-literal=POSTGRES_PASSWORD='YOUR_SECURE_PASSWORD' \
  --from-literal=POSTGRES_DB=streaming_db

# Replicate database secret to app namespaces
for ns in ingest processor cdn; do
  kubectl create secret generic app-database-secret \
    -n $ns \
    --from-literal=DB_HOST=postgres.database.svc.cluster.local \
    --from-literal=DB_PORT=5432 \
    --from-literal=DB_USER=streaming \
    --from-literal=DB_PASSWORD='YOUR_SECURE_PASSWORD' \
    --from-literal=DB_NAME=streaming_db
done

# S3/MinIO secrets
kubectl create secret generic s3-secret \
  -n storage \
  --from-literal=S3_ACCESS_KEY=minioadmin \
  --from-literal=S3_SECRET_KEY='YOUR_SECURE_PASSWORD'

# Replicate to app namespaces
for ns in ingest cdn; do
  kubectl create secret generic s3-secret \
    -n $ns \
    --from-literal=S3_ACCESS_KEY=minioadmin \
    --from-literal=S3_SECRET_KEY='YOUR_SECURE_PASSWORD' \
    --from-literal=S3_ENDPOINT=http://minio.storage.svc.cluster.local:9000
done

# Docker registry secret (if using private registry)
kubectl create secret docker-registry regcred \
  --docker-server=your-registry.io \
  --docker-username=YOUR_USERNAME \
  --docker-password=YOUR_PASSWORD \
  --docker-email=YOUR_EMAIL \
  -n ingest

# Repeat for other namespaces
kubectl create secret docker-registry regcred \
  --docker-server=your-registry.io \
  --docker-username=YOUR_USERNAME \
  --docker-password=YOUR_PASSWORD \
  --docker-email=YOUR_EMAIL \
  -n processor

kubectl create secret docker-registry regcred \
  --docker-server=your-registry.io \
  --docker-username=YOUR_USERNAME \
  --docker-password=YOUR_PASSWORD \
  --docker-email=YOUR_EMAIL \
  -n cdn
```

### Step 6: Deploy Database and Storage

```bash
# Deploy PostgreSQL
kubectl apply -f k8s/storage/postgres-statefulset.yaml

# Wait for PostgreSQL to be ready
kubectl wait --for=condition=Ready pod/postgres-0 -n database --timeout=300s

# Verify database
kubectl exec -n database postgres-0 -- psql -U streaming -d streaming_db -c "\dt"

# Deploy MinIO
kubectl apply -f k8s/storage/minio-statefulset.yaml

# Wait for MinIO to be ready
kubectl wait --for=condition=Ready pod/minio-0 -n storage --timeout=300s

# Initialize MinIO buckets
kubectl apply -f k8s/storage/minio-init-job.yaml
kubectl wait --for=condition=Complete job/minio-bucket-init -n storage --timeout=120s
```

### Step 7: Build and Push Docker Images

**Option A: Use Pre-built Images**

Update deployment YAMLs to use public images:
```yaml
image: ghcr.io/yourorg/ingest-gateway:latest
```

**Option B: Build Your Own**

```bash
# Set your registry
export REGISTRY=your-registry.io

# Build images
./scripts/build-images.sh

# When prompted, choose 'y' to push to registry
```

### Step 8: Deploy Services

```bash
# Deploy all services
kubectl apply -f k8s/deployments/

# Deploy service definitions
kubectl apply -f k8s/services/

# Wait for deployments to be ready
kubectl wait --for=condition=Available deployment/ingest-gateway \
  -n ingest --timeout=300s

kubectl wait --for=condition=Available deployment/stream-processor \
  -n processor --timeout=300s

kubectl wait --for=condition=Available deployment/cdn-edge-cache \
  -n cdn --timeout=300s

# Verify all services
kubectl get pods -n ingest
kubectl get pods -n processor
kubectl get pods -n cdn
```

### Step 9: Apply Network Policies

```bash
# Apply network policies
kubectl apply -f k8s/network-policies/

# Verify policies
kubectl get networkpolicies -A

# Test connectivity (should work)
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl -m 5 http://stream-processor.processor.svc.cluster.local:8081/health/liveness

# Test blocked connectivity (should fail)
kubectl run test-pod --image=curlimages/curl --rm -it -- \
  curl -m 5 http://postgres.database.svc.cluster.local:5432
```

### Step 10: Configure Autoscaling

```bash
# Deploy HPA configurations
kubectl apply -f k8s/hpa/

# Deploy PodDisruptionBudgets
kubectl apply -f k8s/pdb/

# Verify HPA
kubectl get hpa -A

# Verify PDB
kubectl get pdb -A
```

### Step 11: Setup Ingress and TLS

**For Production (Let's Encrypt):**

```bash
# Update k8s/ingress/ingress.yaml with your domain
# Change: streaming.yourdomain.com to your actual domain

# Apply cluster issuer
kubectl apply -f k8s/ingress/cert-manager-issuer.yaml

# Apply ingress
kubectl apply -f k8s/ingress/ingress.yaml

# Wait for certificate
kubectl get certificate -n cdn -w

# Once ready, access your domain
curl https://streaming.yourdomain.com
```

**For Development (Self-Signed):**

```bash
# Use self-signed issuer
kubectl apply -f k8s/ingress/cert-manager-issuer.yaml

# Apply ingress
kubectl apply -f k8s/ingress/ingress.yaml

# Access via port-forward instead
kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082
```

## Configuration

### Environment Variables

Each service supports configuration via environment variables:

**Ingest Gateway:**
```yaml
env:
- name: PORT
  value: "8080"
- name: NODE_ENV
  value: "production"
- name: LOG_LEVEL
  value: "info"
```

**Stream Processor:**
```yaml
env:
- name: PORT
  value: "8081"
- name: WORKER_THREADS
  value: "4"
```

**CDN Cache:**
```yaml
env:
- name: PORT
  value: "8082"
- name: CACHE_SIZE
  value: "1000"
```

### Resource Tuning

Adjust based on your workload:

```yaml
resources:
  requests:
    cpu: 200m      # Increase for higher load
    memory: 256Mi  # Increase if OOMKilled
  limits:
    cpu: 1000m     # 2x-3x requests
    memory: 512Mi  # 2x requests
```

### HPA Tuning

```yaml
spec:
  minReplicas: 2      # Increase for better availability
  maxReplicas: 10     # Increase for more capacity
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        averageUtilization: 70  # Lower = more headroom
```

## Verification

### Health Checks

```bash
# Check all pods are running
kubectl get pods -A

# Check specific service health
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl http://localhost:8080/health/readiness

kubectl exec -n processor deployment/stream-processor -- \
  curl http://localhost:8081/health/readiness

kubectl exec -n cdn deployment/cdn-edge-cache -- \
  curl http://localhost:8082/health/readiness
```

### Service Connectivity

```bash
# Test ingest -> processor
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl http://stream-processor.processor.svc.cluster.local:8081/health/liveness

# Test ingest -> database
kubectl exec -n ingest deployment/ingest-gateway -- \
  curl postgres.database.svc.cluster.local:5432

# Test cdn -> storage
kubectl exec -n cdn deployment/cdn-edge-cache -- \
  curl http://minio.storage.svc.cluster.local:9000/minio/health/live
```

### Monitoring Access

```bash
# Grafana
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80
# Open: http://localhost:3000 (admin/admin)

# Prometheus
kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090
# Open: http://localhost:9090

# AlertManager
kubectl port-forward -n monitoring svc/prometheus-alertmanager 9093:9093
# Open: http://localhost:9093
```

### API Testing

```bash
# Port-forward services
kubectl port-forward -n ingest svc/ingest-gateway 8080:8080
kubectl port-forward -n processor svc/stream-processor 8081:8081
kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082

# Test APIs
curl http://localhost:8080/health/readiness
curl http://localhost:8081/health/readiness
curl http://localhost:8082/health/readiness

# Test ingest API
curl -X POST http://localhost:8080/api/v1/streams/start \
  -H "Content-Type: application/json" \
  -d '{"streamId":"test-123","metadata":{"title":"Test Stream"}}'

# List streams
curl http://localhost:8082/api/v1/streams
```

## Troubleshooting

### Pods Not Starting

```bash
# Check pod status
kubectl get pods -n <namespace>

# Describe pod for events
kubectl describe pod <pod-name> -n <namespace>

# Check logs
kubectl logs <pod-name> -n <namespace>

# Check previous container logs (if crashed)
kubectl logs <pod-name> -n <namespace> --previous
```

**Common Issues:**
- ImagePullBackOff: Wrong image name or no pull secret
- CrashLoopBackOff: Application error, check logs
- Pending: Insufficient resources or PVC not bound

### Service Connectivity Issues

```bash
# Check service endpoints
kubectl get endpoints -n <namespace>

# Check network policies
kubectl get networkpolicies -n <namespace>

# Test connectivity from debug pod
kubectl run debug --image=nicolaka/netshoot -it --rm -- bash
# Then: curl http://service.namespace.svc.cluster.local:port
```

### Database Connection Errors

```bash
# Check PostgreSQL is running
kubectl get pods -n database

# Check PostgreSQL logs
kubectl logs -n database postgres-0

# Test connection
kubectl exec -n database postgres-0 -- \
  psql -U streaming -d streaming_db -c "SELECT 1"

# Check secrets
kubectl get secret app-database-secret -n ingest -o yaml
```

### Storage Issues

```bash
# Check MinIO is running
kubectl get pods -n storage

# Check MinIO logs
kubectl logs -n storage minio-0

# Check bucket exists
kubectl exec -n storage minio-0 -- \
  mc ls local/video-streams

# Check PVC
kubectl get pvc -n storage
```

### Monitoring Issues

```bash
# Check Prometheus is scraping
kubectl port-forward -n monitoring svc/prometheus-operated 9090:9090
# Open: http://localhost:9090/targets

# Check ServiceMonitors
kubectl get servicemonitors -n monitoring

# Check PrometheusRules
kubectl get prometheusrules -n monitoring

# Check Grafana datasource
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80
# Open: http://localhost:3000 -> Configuration -> Data Sources
```

### Getting Help

```bash
# View all events
kubectl get events -A --sort-by='.lastTimestamp'

# View events for specific namespace
kubectl get events -n <namespace> --sort-by='.lastTimestamp'

# Check resource usage
kubectl top nodes
kubectl top pods -A

# Export logs for support
kubectl logs -n <namespace> <pod-name> > pod.log
```

## Updating the Platform

### Rolling Updates

```bash
# Update image version in deployment YAML
# Then apply
kubectl apply -f k8s/deployments/<service>.yaml

# Watch rollout
kubectl rollout status deployment/<service> -n <namespace>

# Check rollout history
kubectl rollout history deployment/<service> -n <namespace>
```

### Rollback

```bash
# Rollback to previous version
kubectl rollout undo deployment/<service> -n <namespace>

# Rollback to specific revision
kubectl rollout undo deployment/<service> -n <namespace> --to-revision=2
```

## Cleanup

To remove everything:

```bash
# Use cleanup script
./scripts/cleanup.sh

# Or manually
kubectl delete namespace ingest processor cdn database storage monitoring
helm uninstall prometheus -n monitoring
kubectl delete -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml
kubectl delete -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.4/deploy/static/provider/cloud/deploy.yaml
```

## Next Steps

1. **Configure DNS**: Point your domain to ingress external IP
2. **Enable Monitoring Alerts**: Configure Slack/email notifications
3. **Set Up CI/CD**: Automate deployments
4. **Implement Backups**: Database and storage backups
5. **Load Testing**: Validate performance under load
6. **Security Scan**: Scan images and configurations
7. **Documentation**: Create runbooks for your team

## Support

For issues and questions:
- Check [Troubleshooting](#troubleshooting) section
- Review logs and events
- Open GitHub issue
- Contact maintainers

---

**Congratulations!** You've successfully deployed the Cloud-Native Video Streaming Platform. 🎉