#!/bin/bash
# scripts/setup-all.sh

set -e

echo "=========================================="
echo "Cloud-Native Streaming Platform Setup"
echo "=========================================="

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
REGISTRY=${REGISTRY:-"your-registry.io"}
NAMESPACE_PREFIX=${NAMESPACE_PREFIX:-""}

echo -e "${GREEN}Step 1: Checking prerequisites...${NC}"
command -v kubectl >/dev/null 2>&1 || { echo -e "${RED}kubectl is required but not installed.${NC}" >&2; exit 1; }
command -v docker >/dev/null 2>&1 || { echo -e "${RED}docker is required but not installed.${NC}" >&2; exit 1; }
command -v helm >/dev/null 2>&1 || { echo -e "${RED}helm is required but not installed.${NC}" >&2; exit 1; }

echo -e "${GREEN}✓ All prerequisites met${NC}"

echo -e "${YELLOW}Step 2: Creating namespaces...${NC}"
kubectl apply -f k8s/namespaces/

echo -e "${YELLOW}Step 3: Installing cert-manager...${NC}"
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml
kubectl wait --for=condition=Available --timeout=300s deployment/cert-manager -n cert-manager
kubectl wait --for=condition=Available --timeout=300s deployment/cert-manager-webhook -n cert-manager

echo -e "${YELLOW}Step 4: Installing NGINX Ingress Controller...${NC}"
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.4/deploy/static/provider/cloud/deploy.yaml
kubectl wait --for=condition=Available --timeout=300s deployment/ingress-nginx-controller -n ingress-nginx

# Label the ingress-nginx namespace for network policies
kubectl label namespace ingress-nginx name=ingress-nginx --overwrite

echo -e "${YELLOW}Step 5: Installing Prometheus & Grafana...${NC}"
./scripts/setup-monitoring.sh

echo -e "${YELLOW}Step 6: Creating secrets...${NC}"
kubectl apply -f k8s/secrets/

# Create Docker registry secret (update with your credentials)
read -p "Enter Docker registry username (or press Enter to skip): " DOCKER_USER
if [ ! -z "$DOCKER_USER" ]; then
    read -sp "Enter Docker registry password: " DOCKER_PASS
    echo ""
    read -p "Enter Docker registry email: " DOCKER_EMAIL
    
    for ns in ingest processor cdn; do
        kubectl create secret docker-registry regcred \
            --docker-server=$REGISTRY \
            --docker-username=$DOCKER_USER \
            --docker-password=$DOCKER_PASS \
            --docker-email=$DOCKER_EMAIL \
            -n $ns --dry-run=client -o yaml | kubectl apply -f -
    done
    echo -e "${GREEN}✓ Registry secrets created${NC}"
fi

echo -e "${YELLOW}Step 7: Deploying database and storage...${NC}"
kubectl apply -f k8s/storage/postgres-statefulset.yaml
kubectl apply -f k8s/storage/minio-statefulset.yaml

echo "Waiting for database to be ready..."
kubectl wait --for=condition=Ready pod/postgres-0 -n database --timeout=300s

echo "Waiting for MinIO to be ready..."
kubectl wait --for=condition=Ready pod/minio-0 -n storage --timeout=300s

echo "Initializing MinIO buckets..."
kubectl apply -f k8s/storage/minio-init-job.yaml
kubectl wait --for=condition=Complete job/minio-bucket-init -n storage --timeout=120s

echo -e "${YELLOW}Step 8: Building and pushing Docker images...${NC}"
read -p "Build and push images? (y/n): " BUILD_IMAGES
if [ "$BUILD_IMAGES" = "y" ]; then
    ./scripts/build-images.sh
fi

echo -e "${YELLOW}Step 9: Deploying services...${NC}"
kubectl apply -f k8s/deployments/
kubectl apply -f k8s/services/

echo "Waiting for deployments to be ready..."
kubectl wait --for=condition=Available deployment/ingest-gateway -n ingest --timeout=300s
kubectl wait --for=condition=Available deployment/stream-processor -n processor --timeout=300s
kubectl wait --for=condition=Available deployment/cdn-edge-cache -n cdn --timeout=300s

echo -e "${YELLOW}Step 10: Applying network policies...${NC}"
kubectl apply -f k8s/network-policies/

echo -e "${YELLOW}Step 11: Setting up autoscaling...${NC}"
kubectl apply -f k8s/hpa/
kubectl apply -f k8s/pdb/

echo -e "${YELLOW}Step 12: Configuring ingress...${NC}"
kubectl apply -f k8s/ingress/

echo ""
echo -e "${GREEN}=========================================="
echo "Setup completed successfully!"
echo "==========================================${NC}"
echo ""
echo "Access your services:"
echo "  Grafana Dashboard: kubectl port-forward -n monitoring svc/grafana 3000:80"
echo "  Prometheus: kubectl port-forward -n monitoring svc/prometheus 9090:9090"
echo "  CDN Service: kubectl port-forward -n cdn svc/cdn-edge-cache 8082:8082"
echo ""
echo "View pod status:"
echo "  kubectl get pods -A"
echo ""
echo "View logs:"
echo "  kubectl logs -f -n ingest deployment/ingest-gateway"
echo "  kubectl logs -f -n processor deployment/stream-processor"
echo "  kubectl logs -f -n cdn deployment/cdn-edge-cache"
echo ""