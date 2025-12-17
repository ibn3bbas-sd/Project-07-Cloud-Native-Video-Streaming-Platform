#!/bin/bash
# scripts/cleanup.sh

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${RED}========================================${NC}"
echo -e "${RED}Cloud-Native Streaming Platform Cleanup${NC}"
echo -e "${RED}========================================${NC}"
echo ""
echo -e "${YELLOW}This will delete all resources created by this project.${NC}"
echo -e "${YELLOW}This action cannot be undone!${NC}"
echo ""

read -p "Are you sure you want to continue? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Cleanup cancelled."
    exit 0
fi

echo ""
echo -e "${YELLOW}Starting cleanup...${NC}"

# Function to safely delete resources
safe_delete() {
    local resource=$1
    local namespace=$2
    
    if kubectl get $resource -n $namespace &> /dev/null; then
        echo "Deleting $resource in namespace $namespace..."
        kubectl delete $resource -n $namespace --all --wait=true --timeout=60s || true
    fi
}

# Delete application resources
echo -e "${YELLOW}Step 1: Deleting application deployments...${NC}"
for ns in ingest processor cdn; do
    safe_delete "deployment" $ns
    safe_delete "service" $ns
    safe_delete "hpa" $ns
    safe_delete "pdb" $ns
    safe_delete "networkpolicy" $ns
    safe_delete "secret" $ns
done

# Delete database and storage
echo -e "${YELLOW}Step 2: Deleting database and storage...${NC}"
safe_delete "statefulset" "database"
safe_delete "service" "database"
safe_delete "pvc" "database"
safe_delete "secret" "database"
safe_delete "configmap" "database"

safe_delete "statefulset" "storage"
safe_delete "service" "storage"
safe_delete "pvc" "storage"
safe_delete "secret" "storage"
safe_delete "job" "storage"

# Delete monitoring stack
echo -e "${YELLOW}Step 3: Deleting monitoring stack...${NC}"
helm uninstall prometheus -n monitoring --wait || true
safe_delete "servicemonitor" "monitoring"
safe_delete "prometheusrule" "monitoring"

# Delete ingress
echo -e "${YELLOW}Step 4: Deleting ingress resources...${NC}"
kubectl delete ingress --all -n cdn --wait=true --timeout=60s || true
kubectl delete certificate --all -n cdn --wait=true --timeout=60s || true
kubectl delete clusterissuer --all --wait=true --timeout=60s || true

# Delete namespaces
echo -e "${YELLOW}Step 5: Deleting namespaces...${NC}"
for ns in ingest processor cdn database storage monitoring; do
    if kubectl get namespace $ns &> /dev/null; then
        echo "Deleting namespace: $ns"
        kubectl delete namespace $ns --wait=true --timeout=120s || true
    fi
done

# Delete NGINX Ingress Controller
echo -e "${YELLOW}Step 6: Deleting NGINX Ingress Controller...${NC}"
read -p "Delete NGINX Ingress Controller? (y/n): " DELETE_NGINX
if [ "$DELETE_NGINX" = "y" ]; then
    kubectl delete -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.4/deploy/static/provider/cloud/deploy.yaml || true
    kubectl delete namespace ingress-nginx --wait=true --timeout=120s || true
fi

# Delete cert-manager
echo -e "${YELLOW}Step 7: Deleting cert-manager...${NC}"
read -p "Delete cert-manager? (y/n): " DELETE_CERT_MANAGER
if [ "$DELETE_CERT_MANAGER" = "y" ]; then
    kubectl delete -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml || true
    kubectl delete namespace cert-manager --wait=true --timeout=120s || true
fi

# Clean up any remaining PVCs
echo -e "${YELLOW}Step 8: Cleaning up remaining PVCs...${NC}"
kubectl get pvc -A | grep -E "ingest|processor|cdn|database|storage|monitoring" | awk '{print $1,$2}' | while read ns pvc; do
    kubectl delete pvc $pvc -n $ns || true
done

# Clean up any remaining PVs
echo -e "${YELLOW}Step 9: Cleaning up remaining PVs...${NC}"
kubectl get pv | grep -E "ingest|processor|cdn|database|storage|monitoring" | awk '{print $1}' | while read pv; do
    kubectl delete pv $pv || true
done

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Cleanup completed!${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "Verification commands:"
echo "  kubectl get namespaces"
echo "  kubectl get pvc -A"
echo "  kubectl get pv"
echo ""
echo "If any resources remain stuck, you can force delete with:"
echo "  kubectl delete namespace <namespace> --force --grace-period=0"
echo ""