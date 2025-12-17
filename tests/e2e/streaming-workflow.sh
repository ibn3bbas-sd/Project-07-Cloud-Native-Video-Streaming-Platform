#!/bin/bash

# End-to-end test script for the streaming workflow
# This script tests the complete workflow from stream creation to content retrieval.

set -e

# Define service URLs
INGEST_GATEWAY_URL="http://localhost:8080"
STREAM_PROCESSOR_URL="http://localhost:8081"
CDN_EDGE_CACHE_URL="http://localhost:8082"

# Step 1: Create a new stream
stream_id=$(curl -s -X POST "$INGEST_GATEWAY_URL/streams" -H "Content-Type: application/json" -d '{"name": "e2e-test-stream"}' | jq -r '.id')
if [ -z "$stream_id" ]; then
  echo "Failed to create stream."
  exit 1
fi

echo "Stream created with ID: $stream_id"

# Step 2: Process a stream segment
response=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$STREAM_PROCESSOR_URL/process" -H "Content-Type: application/json" -d '{"stream_id": "$stream_id", "segment": "test-segment"}')
if [ "$response" -ne 200 ]; then
  echo "Failed to process stream segment. HTTP status: $response"
  exit 1
fi

echo "Stream segment processed successfully."

# Step 3: Retrieve content from the CDN
response=$(curl -s -o /dev/null -w "%{http_code}" -X GET "$CDN_EDGE_CACHE_URL/cache/$stream_id/test-content")
if [ "$response" -ne 200 ]; then
  echo "Failed to retrieve content. HTTP status: $response"
  exit 1
fi

echo "Content retrieved successfully from CDN."

echo "End-to-end streaming workflow test passed."
