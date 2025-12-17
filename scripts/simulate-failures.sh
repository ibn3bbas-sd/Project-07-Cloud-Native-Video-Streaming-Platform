#!/bin/bash
# scripts/simulate-failures.sh

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCENARIO=$1
SERVICE=$2

function show_help {
    echo "Usage: ./simulate-failures.sh <scenario> [service]"
    echo ""
    echo "Scenarios:"
    echo "  pod-crash <service>     - Simulate a pod crash"
    echo "  database-failure        - Simulate database unavailability"
    echo "  high-load <service>     - Simulate high load on a service"
    echo "  network-partition       - Simulate network partition"
    echo "  storage-failure         - Simulate storage unavailability"
    echo "  resource-exhaustion     - Simulate resource exhaustion"
    echo ""
    echo "Services: ingest, processor, cdn"
    echo ""
    echo "Examples:"
    echo "  ./simulate-failures.sh pod-crash ingest"
    echo "  ./simulate-failures.sh database-failure"
    echo "  ./simulate-failures.sh high-load cdn"
}

function monitor_recovery {
    local namespace=$1
    local deployment=$2
    
    echo -e "${BLUE}Monitoring recovery...${NC}"
    echo "Press Ctrl+C to stop monitoring"
    echo ""
    
    while true; do
        echo "Pod Status:"
        kubectl get pods -n $namespace -l app=$deployment
        echo ""
        echo "Events:"
        kubectl get events -n $namespace --sort-by='.lastTimestamp' | tail -5
        echo ""
        sleep 5
    done
}

function pod_crash {
    local service=$1
    local namespace=""
    local deployment=""
    
    case $service in
        ingest)
            namespace="ingest"
            deployment="ingest-gateway"
            ;;
        processor)
            namespace="processor"
            deployment="stream-processor"
            ;;
        cdn)
            namespace="cdn"
            deployment="cdn-edge-cache"
            ;;
        *)
            echo -e "${RED}Invalid service: $service${NC}"
            echo "Valid services: ingest, processor, cdn"
            exit 1
            ;;
    esac
    
    echo -e "${YELLOW}=== Scenario 1: Pod Crash ===${NC}"
    echo "Simulating crash for $deployment in namespace $namespace"
    echo ""
    
    # Get a random pod
    POD=$(kubectl get pods -n $namespace -l app=$deployment -o jsonpath='{.items[0].metadata.name}')
    
    echo -e "${RED}Deleting pod: $POD${NC}"
    kubectl delete pod $POD -n $namespace
    
    echo ""
    echo "Expected behavior:"
    echo "  ✓ Kubernetes detects pod termination"
    echo "  ✓ New pod is automatically created"
    echo "  ✓ Liveness probe ensures pod is healthy"
    echo "  ✓ HPA may scale up if needed"
    echo "  ✓ Alert is triggered in monitoring"
    echo ""
    
    sleep 2
    monitor_recovery $namespace $deployment
}

function database_failure {
    echo -e "${YELLOW}=== Scenario 2: Database Failure ===${NC}"
    echo "Simulating PostgreSQL database failure"
    echo ""
    
    echo -e "${RED}Scaling database to 0 replicas...${NC}"
    kubectl scale statefulset postgres -n database --replicas=0
    
    echo ""
    echo "Expected behavior:"
    echo "  ✓ Services detect database unavailability"
    echo "  ✓ Readiness probes fail"
    echo "  ✓ Pods marked as unhealthy"
    echo "  ✓ Alerts triggered for database connectivity"
    echo "  ✓ Services queue requests or return errors"
    echo ""
    
    echo "Waiting 30 seconds..."
    sleep 30
    
    echo "Checking service health..."
    for ns in ingest processor cdn; do
        echo ""
        echo "Namespace: $ns"
        kubectl get pods -n $ns
    done
    
    echo ""
    read -p "Press Enter to restore database..."
    
    echo -e "${GREEN}Restoring database...${NC}"
    kubectl scale statefulset postgres -n database --replicas=1
    
    echo "Waiting for database to be ready..."
    kubectl wait --for=condition=Ready pod/postgres-0 -n database --timeout=300s
    
    echo -e "${GREEN}✓ Database restored${NC}"
    echo ""
    echo "Services should automatically recover"
}

function high_load {
    local service=$1
    local namespace=""
    local deployment=""
    local url=""
    
    case $service in
        ingest)
            namespace="ingest"
            deployment="ingest-gateway"
            url="http://ingest-gateway.ingest.svc.cluster.local:8080/api/v1/streams"
            ;;
        processor)
            namespace="processor"
            deployment="stream-processor"
            url="http://stream-processor.processor.svc.cluster.local:8081/api/v1/jobs"
            ;;
        cdn)
            namespace="cdn"
            deployment="cdn-edge-cache"
            url="http://cdn-edge-cache.cdn.svc.cluster.local:8082/api/v1/streams"
            ;;
        *)
            echo -e "${RED}Invalid service: $service${NC}"
            exit 1
            ;;
    esac
    
    echo -e "${YELLOW}=== Scenario 3: High Load ===${NC}"
    echo "Simulating high load on $deployment"
    echo ""
    
    # Create a load generator pod
    cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: load-generator
  namespace: $namespace
spec:
  containers:
  - name: load-generator
    image: williamyeh/hey:latest
    command: ["hey"]
    args:
      - "-z"
      - "300s"
      - "-c"
      - "50"
      - "-q"
      - "100"
      - "$url"
  restartPolicy: Never
EOF
    
    echo "Load generator started"
    echo ""
    echo "Expected behavior:"
    echo "  ✓ CPU/Memory usage increases"
    echo "  ✓ HPA detects high resource usage"
    echo "  ✓ Additional pods are scaled up"
    echo "  ✓ Load is distributed across pods"
    echo "  ✓ Response times remain acceptable"
    echo ""
    
    echo "Monitoring HPA and pods..."
    echo ""
    
    for i in {1..60}; do
        echo "=== Iteration $i/60 ==="
        echo "HPA Status:"
        kubectl get hpa -n $namespace
        echo ""
        echo "Pod Status:"
        kubectl get pods -n $namespace -l app=$deployment
        echo ""
        sleep 5
    done
    
    echo "Cleaning up load generator..."
    kubectl delete pod load-generator -n $namespace --ignore-not-found=true
}

function network_partition {
    echo -e "${YELLOW}=== Scenario 4: Network Partition ===${NC}"
    echo "Simulating network partition between services"
    echo ""
    
    echo -e "${RED}Applying restrictive network policy...${NC}"
    
    cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-all-test
  namespace: processor
spec:
  podSelector:
    matchLabels:
      app: stream-processor
  policyTypes:
  - Ingress
  - Egress
EOF
    
    echo ""
    echo "Expected behavior:"
    echo "  ✓ Ingest gateway cannot reach processor"
    echo "  ✓ Connection timeouts occur"
    echo "  ✓ Readiness probes may fail"
    echo "  ✓ Alerts triggered for connectivity issues"
    echo ""
    
    echo "Waiting 60 seconds..."
    sleep 60
    
    echo "Checking connectivity..."
    kubectl exec -n ingest deployment/ingest-gateway -- curl -m 5 http://stream-processor.processor.svc.cluster.local:8081/health/liveness || echo "Connection failed as expected"
    
    echo ""
    read -p "Press Enter to restore network connectivity..."
    
    echo -e "${GREEN}Removing restrictive policy...${NC}"
    kubectl delete networkpolicy deny-all-test -n processor
    
    echo -e "${GREEN}✓ Network connectivity restored${NC}"
}

function storage_failure {
    echo -e "${YELLOW}=== Scenario 5: Storage Failure ===${NC}"
    echo "Simulating MinIO storage failure"
    echo ""
    
    echo -e "${RED}Scaling MinIO to 0 replicas...${NC}"
    kubectl scale statefulset minio -n storage --replicas=0
    
    echo ""
    echo "Expected behavior:"
    echo "  ✓ Services cannot access object storage"
    echo "  ✓ Upload/download operations fail"
    echo "  ✓ Error metrics increase"
    echo "  ✓ Alerts triggered"
    echo ""
    
    echo "Waiting 30 seconds..."
    sleep 30
    
    echo "Testing storage access..."
    kubectl exec -n cdn deployment/cdn-edge-cache -- python -c "import boto3; boto3.client('s3', endpoint_url='http://minio.storage.svc.cluster.local:9000').list_buckets()" || echo "Storage access failed as expected"
    
    echo ""
    read -p "Press Enter to restore storage..."
    
    echo -e "${GREEN}Restoring MinIO...${NC}"
    kubectl scale statefulset minio -n storage --replicas=1
    
    echo "Waiting for MinIO to be ready..."
    kubectl wait --for=condition=Ready pod/minio-0 -n storage --timeout=300s
    
    echo -e "${GREEN}✓ Storage restored${NC}"
}

function resource_exhaustion {
    echo -e "${YELLOW}=== Scenario 6: Resource Exhaustion ===${NC}"
    echo "Simulating resource exhaustion"
    echo ""
    
    echo "Creating memory-intensive workload..."
    
    cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: memory-hog
  namespace: cdn
spec:
  containers:
  - name: memory-hog
    image: polinux/stress
    command: ["stress"]
    args:
      - "--vm"
      - "1"
      - "--vm-bytes"
      - "512M"
      - "--vm-hang"
      - "0"
    resources:
      requests:
        memory: "256Mi"
      limits:
        memory: "512Mi"
  restartPolicy: Never
EOF
    
    echo ""
    echo "Expected behavior:"
    echo "  ✓ Pod consumes allocated memory"
    echo "  ✓ May trigger OOMKilled if exceeds limits"
    echo "  ✓ Monitoring shows high memory usage"
    echo "  ✓ Alerts may trigger"
    echo ""
    
    echo "Monitoring for 60 seconds..."
    sleep 60
    
    kubectl get pods -n cdn memory-hog
    kubectl describe pod -n cdn memory-hog | tail -20
    
    echo ""
    echo "Cleaning up..."
    kubectl delete pod memory-hog -n cdn --ignore-not-found=true
}

# Main script
if [ -z "$SCENARIO" ]; then
    show_help
    exit 1
fi

case $SCENARIO in
    pod-crash)
        if [ -z "$SERVICE" ]; then
            echo -e "${RED}Service required for pod-crash scenario${NC}"
            show_help
            exit 1
        fi
        pod_crash $SERVICE
        ;;
    database-failure)
        database_failure
        ;;
    high-load)
        if [ -z "$SERVICE" ]; then
            echo -e "${RED}Service required for high-load scenario${NC}"
            show_help
            exit 1
        fi
        high_load $SERVICE
        ;;
    network-partition)
        network_partition
        ;;
    storage-failure)
        storage_failure
        ;;
    resource-exhaustion)
        resource_exhaustion
        ;;
    *)
        echo -e "${RED}Unknown scenario: $SCENARIO${NC}"
        show_help
        exit 1
        ;;
esac