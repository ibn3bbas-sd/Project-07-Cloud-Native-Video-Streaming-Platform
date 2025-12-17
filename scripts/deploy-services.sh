# scripts/deploy-services.sh
#!/bin/bash

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${YELLOW}Deploying Services...${NC}"

# Deploy database and storage
echo "Deploying database..."
kubectl apply -f k8s/storage/postgres-statefulset.yaml
kubectl wait --for=condition=Ready pod/postgres-0 -n database --timeout=300s

echo "Deploying storage..."
kubectl apply -f k8s/storage/minio-statefulset.yaml
kubectl wait --for=condition=Ready pod/minio-0 -n storage --timeout=300s

echo "Initializing storage..."
kubectl apply -f k8s/storage/minio-init-job.yaml
kubectl wait --for=condition=Complete job/minio-bucket-init -n storage --timeout=120s

# Deploy services
echo "Deploying application services..."
kubectl apply -f k8s/deployments/
kubectl apply -f k8s/services/

echo "Waiting for services..."
kubectl wait --for=condition=Available deployment/ingest-gateway -n ingest --timeout=300s
kubectl wait --for=condition=Available deployment/stream-processor -n processor --timeout=300s
kubectl wait --for=condition=Available deployment/cdn-edge-cache -n cdn --timeout=300s

echo -e "${GREEN}✓ All services deployed${NC}"