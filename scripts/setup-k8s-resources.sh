#!/bin/bash
set -euo pipefail

echo "=========================================="
echo " Kubernetes Platform Deployment Started"
echo "=========================================="

echo "[1/8] Creating namespaces..."
kubectl apply -f k8s/namespaces/

echo "[2/8] Creating secrets..."
kubectl apply -f k8s/secrets/

echo "[3/8] Deploying storage and databases..."
kubectl apply -f k8s/storage/

echo "[4/8] Deploying workloads..."
kubectl apply -f k8s/deployments/

echo "[5/8] Exposing services..."
kubectl apply -f k8s/services/

echo "[6/8] Applying network policies..."
kubectl apply -f k8s/network-policies/

echo "[7/8] Configuring ingress..."
kubectl apply -f k8s/ingress/

echo "[8/8] Setting up autoscaling and disruption budgets..."
kubectl apply -f k8s/hpa/
kubectl apply -f k8s/pdb/

echo "=========================================="
echo " Kubernetes Platform Deployment Complete"
echo "=========================================="