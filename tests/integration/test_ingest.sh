#!/bin/bash

# Integration test for the ingest gateway service
# This script assumes the ingest gateway service is running locally or in a test environment.

set -e

# Define test variables
INGEST_GATEWAY_URL="http://localhost:8080"

# Test creating a new stream
response=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$INGEST_GATEWAY_URL/streams" -H "Content-Type: application/json" -d '{"name": "test-stream"}')
if [ "$response" -ne 201 ]; then
  echo "Failed to create stream. HTTP status: $response"
  exit 1
fi

echo "Ingest gateway integration test passed."
