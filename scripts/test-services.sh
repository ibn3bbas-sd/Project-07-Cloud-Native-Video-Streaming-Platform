# scripts/test-services.sh
#!/bin/bash

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${YELLOW}Testing Services...${NC}"
echo ""

test_endpoint() {
    local name=$1
    local namespace=$2
    local deployment=$3
    local port=$4
    local path=$5
    
    echo -n "Testing $name... "
    
    if kubectl exec -n $namespace deployment/$deployment -- \
       curl -sf http://localhost:$port$path > /dev/null 2>&1; then
        echo -e "${GREEN}✓ PASS${NC}"
        return 0
    else
        echo -e "${RED}✗ FAIL${NC}"
        return 1
    fi
}

# Test health endpoints
test_endpoint "Ingest Gateway Liveness" "ingest" "ingest-gateway" "8080" "/health/liveness"
test_endpoint "Ingest Gateway Readiness" "ingest" "ingest-gateway" "8080" "/health/readiness"
test_endpoint "Stream Processor Liveness" "processor" "stream-processor" "8081" "/health/liveness"
test_endpoint "Stream Processor Readiness" "processor" "stream-processor" "8081" "/health/readiness"
test_endpoint "CDN Cache Liveness" "cdn" "cdn-edge-cache" "8082" "/health/liveness"
test_endpoint "CDN Cache Readiness" "cdn" "cdn-edge-cache" "8082" "/health/readiness"

echo ""
echo "Testing connectivity..."

echo -n "Ingest → Processor... "
if kubectl exec -n ingest deployment/ingest-gateway -- \
   curl -sf http://stream-processor.processor.svc.cluster.local:8081/health/liveness > /dev/null 2>&1; then
    echo -e "${GREEN}✓ PASS${NC}"
else
    echo -e "${RED}✗ FAIL${NC}"
fi

echo -n "Database... "
if kubectl exec -n database postgres-0 -- pg_isready -U streaming > /dev/null 2>&1; then
    echo -e "${GREEN}✓ PASS${NC}"
else
    echo -e "${RED}✗ FAIL${NC}"
fi

echo ""
echo -e "${GREEN}Testing complete!${NC}"
kubectl get pods -n ingest
kubectl get pods -n processor
kubectl get pods -n cdn